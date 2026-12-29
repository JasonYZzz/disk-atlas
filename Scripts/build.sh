#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
bin="$(swift build -c release --show-bin-path)"
arch="$(uname -m)"
mkdir -p dist
stage="$(mktemp -d "$PWD/dist/.package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Disk Atlas.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Scripts/Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/"
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
  other=x86_64
  if [[ "$arch" == x86_64 ]]; then other=arm64; fi
  flags=(--triple "$other-apple-macosx14.0" --scratch-path ".build/$other")
  swift build -c release "${flags[@]}"
  alt="$(swift build -c release "${flags[@]}" --show-bin-path)"
  for name in DiskAtlas atlas; do
    lipo -create "$bin/$name" "$alt/$name" -output "$app/Contents/MacOS/$name"
    lipo "$app/Contents/MacOS/$name" -verify_arch arm64 x86_64
  done
  arch=universal
else
  cp "$bin/DiskAtlas" "$bin/atlas" "$app/Contents/MacOS/"
fi
swift Scripts/Icon.swift "$stage/AppIcon.iconset"
iconutil -c icns "$stage/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
identity="${SIGN_IDENTITY:--}"
codesign --force --options runtime --sign "$identity" "$app/Contents/MacOS/atlas"
codesign --force --options runtime --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
zip="Disk-Atlas-$arch.zip"
ditto -c -k --norsrc --keepParent "$app" "$stage/$zip"
mv "$stage/$zip" dist/
(cd dist && shasum -a 256 "$zip" | tee "$zip.sha256")
# Keep the bundle inside the ZIP so Spotlight only lists the installed app.
ln -s "$zip" "$stage/current.zip"
mv -f "$stage/current.zip" dist/current.zip
if [[ "${INSTALL:-0}" == 1 ]]; then Scripts/install.sh; fi

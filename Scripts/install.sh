#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -f dist/current.zip ]]; then
  echo '请先运行 Scripts/build.sh' >&2
  exit 1
fi
folder="${ATLAS_INSTALL_DIR:-/Applications}"
mkdir -p "$folder"
installed="$folder/Disk Atlas.app"
if [[ -L "$installed" ]]; then echo '安装位置是链接，已停止。' >&2; exit 1; fi
if [[ -e "$installed" ]]; then
  [[ "$(plutil -extract CFBundleIdentifier raw "$installed/Contents/Info.plist")" == 'io.github.JasonYZzz.DiskAtlas' ]] || exit 1
  if pgrep -x DiskAtlas >/dev/null; then echo '请先退出 Disk Atlas，再更新应用。' >&2; exit 1; fi
fi
stage=$(mktemp -d "$folder/.disk-atlas.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto -x -k dist/current.zip "$stage"
[[ "$(plutil -extract CFBundleIdentifier raw "$stage/Disk Atlas.app/Contents/Info.plist")" == 'io.github.JasonYZzz.DiskAtlas' ]] || exit 1
codesign --verify --deep --strict "$stage/Disk Atlas.app"
# Swap on the same volume. Existing installations stay intact if staging fails.
swift - "$stage/Disk Atlas.app" "$installed" <<'SWIFT'
import Darwin
import Foundation
let src = CommandLine.arguments[1], dst = CommandLine.arguments[2]
let flags = FileManager.default.fileExists(atPath: dst) ? RENAME_SWAP : RENAME_EXCL
if renamex_np(src, dst, UInt32(flags)) != 0 {
  perror("安装未完成")
  exit(1)
}
SWIFT
printf '已安装 %s · %s\n' "$installed" "$(plutil -extract CFBundleShortVersionString raw "$installed/Contents/Info.plist")"

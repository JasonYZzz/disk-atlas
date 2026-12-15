#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dev="$(xcode-select -p)"
if [[ "$dev" == */CommandLineTools ]]; then
  fw="$dev/Library/Developer/Frameworks"
  export DYLD_FRAMEWORK_PATH="$fw"
  swift test --disable-xctest -Xswiftc "-F$fw" -Xswiftc -plugin-path -Xswiftc "$dev/usr/lib/swift/host/plugins/testing" -Xlinker "-F$fw" -Xlinker -rpath -Xlinker "$fw" -Xlinker -rpath -Xlinker "$dev/Library/Developer/usr/lib" "$@"
else
  swift test "$@"
fi

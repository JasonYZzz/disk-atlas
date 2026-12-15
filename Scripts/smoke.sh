#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bin="dist/Disk Atlas.app/Contents/MacOS/atlas"
scope=$(mktemp -d)
trap 'rm -f "$scope/private-name.mov"; rmdir "$scope"' EXIT
printf 'Sample clip' > "$scope/private-name.mov"
summary=$("$bin" scan "$scope" --json --goal-gb 1)
! grep -q 'private-name' <<<"$summary" || exit 1
[[ "$(plutil -extract files raw -o - - <<<"$summary")" == 1 ]]
[[ "$(plutil -extract shortfallBytes raw -o - - <<<"$summary")" == 1000000000 ]]
[[ "$("$bin" scan "$scope" --paths)" == *private-name.mov* ]]
if "$bin" scan "$scope" --goal-gb nan >/dev/null 2>&1; then exit 1; fi
echo "CLI smoke test passed"

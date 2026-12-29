#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto -x -k dist/current.zip "$stage"
codesign --verify --deep --strict "$stage/Disk Atlas.app"
bin="$stage/Disk Atlas.app/Contents/MacOS/atlas"
scope="$stage/scope"
mkdir "$scope"
printf 'Sample clip' > "$scope/private-name.mov"
summary=$("$bin" scan "$scope" --json --goal-gb 1)
! grep -q 'private-name' <<<"$summary" || exit 1
[[ "$(plutil -extract files raw -o - - <<<"$summary")" == 1 ]]
[[ "$(plutil -extract shortfallBytes raw -o - - <<<"$summary")" == 1000000000 ]]
[[ "$("$bin" scan "$scope" --paths)" == *private-name.mov* ]]
if "$bin" scan "$scope" --goal-gb nan >/dev/null 2>&1; then exit 1; fi
echo "CLI smoke test passed"
final=$("$bin" scan "$scope" --json --available-gb 0.000000001)
[[ "$(plutil -extract requiredBytes raw -o - - <<<"$final")" == 0 ]]
[[ "$(plutil -extract partial raw -o - - <<<"$final")" == false ]]
! grep -q 'private-name' <<<"$final" || exit 1
if "$bin" scan "$scope" --goal-gb 2 --available-gb 10 >/dev/null 2>&1; then exit 1; fi
echo "Goal and coverage checks passed"
overview=$("$bin" scan "$scope" --overview --json)
[[ "$(plutil -extract overview raw -o - - <<<"$overview")" == true ]]
[[ "$(plutil -extract files raw -o - - <<<"$overview")" == 1 ]]
! grep -q 'private-name' <<<"$overview" || exit 1
if "$bin" scan "$scope" --overview --goal-gb 1 >/dev/null 2>&1; then exit 1; fi
echo "Read-only overview checks passed"

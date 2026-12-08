#!/bin/bash
set -euo pipefail

source_dir="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$source_dir/.." && pwd)"
app="$repo/dist/Posture Coach.app"
image="$repo/dist/Posture Coach.dmg"

"$source_dir/build.sh" "$app"
staging="$(mktemp -d "${TMPDIR:-/tmp}/posture-coach.XXXXXXXX")"
trap 'rm -rf "$staging"' EXIT
ditto "$app" "$staging/Posture Coach.app"
ln -s /Applications "$staging/Applications"
hdiutil create -ov -srcfolder "$staging" -volname "Posture Coach" -fs HFS+ -format UDZO "$image"
hdiutil verify "$image"

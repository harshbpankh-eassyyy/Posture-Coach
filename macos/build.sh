#!/bin/bash
set -euo pipefail

source_dir="$(cd "$(dirname "$0")" && pwd)"
project="$(cd "$source_dir/.." && pwd)"
products="$source_dir/build"
app="${1:-$project/dist/Posture Coach.app}"

mkdir -p "$products/PostureCoach.iconset" "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$source_dir/Info.plist" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"

xcrun swift "$source_dir/MakeIcon.swift" "$products/PostureCoach.iconset"
xcrun iconutil -c icns "$products/PostureCoach.iconset" -o "$app/Contents/Resources/PostureCoach.icns"

sources=(
    "$source_dir/PostureCoachApp.swift"
    "$source_dir/Coach.swift"
    "$source_dir/Interface.swift"
    "$source_dir/Camera.swift"
    "$source_dir/PostureTracker.swift"
)
for architecture in arm64 x86_64; do
    xcrun swiftc -warnings-as-errors -O -swift-version 6 -target "${architecture}-apple-macosx14.0" \
        "${sources[@]}" -o "$products/PostureCoach.${architecture}"
done

xcrun lipo -create "$products/PostureCoach.arm64" "$products/PostureCoach.x86_64" -output "$app/Contents/MacOS/PostureCoach"
codesign --force --sign - "$app"
codesign --verify --strict --verbose=2 "$app"

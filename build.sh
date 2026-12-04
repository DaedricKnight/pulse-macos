#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
build="$project/build"
app="$build/Пульс.app"
staged="$build/cache/PulseBundle"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
architecture="$(uname -m)"

mkdir -p "$build/cache"
xcrun --sdk macosx swiftc \
    -sdk "$sdk" \
    -target "$architecture-apple-macosx14.0" \
    -module-cache-path "$build/cache" \
    -swift-version 6 \
    -O \
    "$project"/Sources/*.swift \
    -o "$build/cache/Pulse"

mkdir -p "$staged/Contents/MacOS" "$staged/Contents/Resources"
install -m 755 "$build/cache/Pulse" "$staged/Contents/MacOS/Pulse"
install -m 644 "$project/Resources/Info.plist" "$staged/Contents/Info.plist"
install -m 644 "$project/Resources/AppIcon.icns" "$staged/Contents/Resources/AppIcon.icns"
if xattr -p com.apple.FinderInfo "$staged" >/dev/null 2>&1; then
    xattr -d com.apple.FinderInfo "$staged"
fi
codesign --force --sign - "$staged"
codesign --verify --strict "$staged"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/_CodeSignature"
install -m 755 "$staged/Contents/MacOS/Pulse" "$app/Contents/MacOS/Pulse"
install -m 644 "$staged/Contents/Resources/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
install -m 644 "$staged/Contents/Info.plist" "$app/Contents/Info.plist"
install -m 644 "$staged/Contents/_CodeSignature/CodeResources" "$app/Contents/_CodeSignature/CodeResources"
codesign --verify "$app"
printf '%s\n' "$app"

#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
# Use only the tracked metadata, never the prebuilt executables in build/.
stage="$(mktemp -d "$PWD/build/lumaedge.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/LumaEdge.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp build/LumaEdge.app/Contents/Info.plist "$app/Contents/Info.plist"
cp LICENSE "$app/Contents/Resources/LICENSE"

swift build -c release --arch arm64
swift build -c release --arch x86_64
arm="$(swift build -c release --arch arm64 --show-bin-path)"
intel="$(swift build -c release --arch x86_64 --show-bin-path)"
for executable in LumaEdgeApp lumaedge; do
    lipo -create "$arm/$executable" "$intel/$executable" -output "$app/Contents/MacOS/$executable"
    chmod +x "$app/Contents/MacOS/$executable"
done
ditto "$arm/LumaEdge_RenderingEngine.bundle" "$app/Contents/Resources/LumaEdge_RenderingEngine.bundle"

# Sign nested code first. Ad-hoc signatures are not Developer ID notarization.
codesign --force --sign - "$app/Contents/MacOS/lumaedge"
codesign --force --sign - "$app"
ditto -c -k --norsrc --keepParent "$app" "$stage/LumaEdge.zip"
ditto -x -k "$stage/LumaEdge.zip" "$stage/check"
app="$stage/check/LumaEdge.app"
plist="$app/Contents/Info.plist"
plutil -lint "$plist"
test "$(plutil -extract CFBundleExecutable raw "$plist")" = LumaEdgeApp
test "$(plutil -extract LSMinimumSystemVersion raw "$plist")" = 14.0
version="$(plutil -extract CFBundleShortVersionString raw "$plist")"
if [[ ${GITHUB_REF_TYPE:-} == tag ]]; then
    test "$GITHUB_REF_NAME" = "v$version"
fi
for executable in LumaEdgeApp lumaedge; do
    test -x "$app/Contents/MacOS/$executable"
    lipo "$app/Contents/MacOS/$executable" -verify_arch arm64 x86_64
done
codesign --verify --strict --deep --all-architectures "$app"
"$app/Contents/MacOS/lumaedge" status

mv "$stage/LumaEdge.zip" build/LumaEdge.zip
echo "LumaEdge v$version"
shasum -a 256 build/LumaEdge.zip

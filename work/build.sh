#!/bin/zsh
set -eu
stage=$(mktemp -d "${TMPDIR:-/tmp}/trio.XXXXXX")
app="$stage/Trio.app"
mkdir -p outputs "$app/Contents/MacOS" "$app/Contents/Resources"
cp -X work/Dependencies/SwiftTerm/LICENSE "$app/Contents/Resources/SwiftTerm-LICENSE.txt"
flags=()
if [[ "${RELEASE:-0}" == "1" ]]; then flags=(-O -whole-module-optimization); fi
binary="$app/Contents/MacOS/Trio"
trio_build_architecture() (
    export TRIO_ARCH="$1"
    source work/cache.sh
    trio_ensure_terminal
    swiftc -target "$target" -swift-version 5 -file-prefix-map "$PWD=/Trio" \
        -module-cache-path "$trio_modules" -parse-as-library \
        -I "$trio_terminal" -L "$trio_terminal" -lSwiftTerm "${flags[@]}" \
        work/src/*.swift -o "$2"
)
if [[ "${TRIO_UNIVERSAL:-0}" == 1 ]]; then
    for arch in arm64 x86_64; do
        trio_build_architecture "$arch" "$stage/Trio.$arch"
    done
    xcrun lipo -create "$stage/Trio.arm64" "$stage/Trio.x86_64" -output "$binary"
    for arch in arm64 x86_64; do xcrun lipo "$binary" -verify_arch "$arch"; done
else
    trio_build_architecture "${TRIO_ARCH:-$(uname -m)}" "$binary"
fi
cp -X work/src/library.py work/src/provider.py work/src/limits.py work/src/documents.py work/src/account{,-pro}.yml work/src/engine.py work/src/Trio.icns "$app/Contents/Resources/"
cp -X work/src/Info.plist "$app/Contents/"
if [[ -n "${TRIO_BUNDLE_ID:-}" ]]; then
    plutil -replace CFBundleIdentifier -string "$TRIO_BUNDLE_ID" "$app/Contents/Info.plist"
fi
bundle_id="$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")"
codesign --force --sign "${TRIO_SIGNING_IDENTITY:--}" --timestamp=none --identifier "$bundle_id" "$app"
codesign --verify --deep --strict "$app"
echo "$app" > work/build-path
if [[ "${RELEASE:-0}" == "1" ]]; then ditto -c -k --keepParent --norsrc --noextattr "$app" "$stage/Trio.zip"; mv -f "$stage/Trio.zip" outputs/Trio.zip;fi
echo "Signed $app"

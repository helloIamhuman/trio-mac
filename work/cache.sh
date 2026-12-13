#!/bin/zsh
# Source from work/test.sh, work/term.sh or work/build.sh at the project root.
# Compiler artifacts do not belong in a synced project or its source archive.
set -eu
setopt pipefail
trio_arch="${TRIO_ARCH:-$(uname -m)}"
case "$trio_arch" in
    arm64|x86_64) ;;
    *) print -u2 "Choose arm64 or x86_64."; exit 1 ;;
esac
target="$trio_arch-apple-macosx14.0"
vendor=work/Dependencies/SwiftTerm
trio_cache_base="$(getconf DARWIN_USER_CACHE_DIR)"
if [[ -z "$trio_cache_base" || "$trio_cache_base" != /* || ! -d "$trio_cache_base" || ! -O "$trio_cache_base" ]]; then
    print -u2 'A private macOS user cache folder is required to build Trio.'
    exit 1
fi
trio_cache="${trio_cache_base%/}/io.github.helloiamhuman.trio.build"
if [[ -L "$trio_cache" || ( -e "$trio_cache" && ! -O "$trio_cache" ) ]]; then
    print -u2 'Unexpected Trio cache destination.'
    exit 1
fi
if [[ ! -d "$vendor/Sources/SwiftTerm" ]]; then
    print -u2 'SwiftTerm is missing. Extract the full Trio source archive and run from the project root.'
    exit 1
fi
if [[ -e "$vendor/.git" ]]; then
    [[ "$(git -C "$vendor" rev-parse HEAD)" == "222bb3b8dfeeb64ebc37873f5564e5fd241fcbb5" ]] || exit 3
fi
# Invalidate the local dependency for a new compiler, SDK, flags or edited source.
trio_toolchain="$( { print -r -- "$target"; xcrun --show-sdk-path; xcrun --show-sdk-build-version; swiftc -version 2>&1; } | shasum -a 256 | cut -c1-24 )"
trio_term_key="$(shasum -a 256 work/cache.sh work/term.sh "$vendor"/Sources/SwiftTerm/**/*.swift | shasum -a 256 | cut -c1-24)"
trio_modules="$trio_cache/$trio_toolchain/modules"
trio_terminal="$trio_cache/$trio_toolchain/SwiftTerm-$trio_term_key"
(umask 077; mkdir -p "$trio_modules" "$trio_terminal")
trio_ensure_terminal() {
    if [[ ! -s "$trio_terminal/libSwiftTerm.a" || ! -s "$trio_terminal/SwiftTerm.swiftmodule" || ! -f "$trio_terminal/target.txt" ]] || [[ "$(cat "$trio_terminal/target.txt")" != "$target" ]]; then
        zsh work/term.sh
    fi
}

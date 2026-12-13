#!/bin/zsh
set -eu
source work/cache.sh
out=$(mktemp -d "${TMPDIR:-/tmp}/trio.term.XXXXXX")
cat > "$out/TrioBuildInfo.swift" <<'SWIFT'
public enum SwiftTermBuildInfo {
    public static let branch:String?=nil
    public static let tag:String?="v1.21.0"
    public static let version:String="1.21.0"
}
SWIFT
# AppKit rendering only. No Xcode Metal toolchain or SwiftPM plug-ins required.
swiftc -target "$target" -file-prefix-map "$PWD=/Trio" -file-prefix-map "$out=/Trio/Generated" -swift-version 5 -parse-as-library -O -whole-module-optimization -module-cache-path "$trio_modules" -emit-module -emit-library -static -module-name SwiftTerm -emit-module-path "$out/SwiftTerm.swiftmodule" -o "$out/libSwiftTerm.a" "$out/TrioBuildInfo.swift" "$vendor"/Sources/SwiftTerm/**/*.swift
# Publish only fully compiled files. A failed build leaves an existing cache usable.
printf "%s\n" "$target" > "$out/target.txt"
mv -f "$out/libSwiftTerm.a" "$out/SwiftTerm.swiftmodule" "$trio_terminal/"
mv -f "$out/target.txt" "$trio_terminal/"

#!/bin/zsh
set -eu
source work/cache.sh
trio_ensure_terminal
checks=$(mktemp -d "${TMPDIR:-/tmp}/trio.tests.XXXXXX")
python3 -B work/test_new.py
python3 -B work/qa/test_inputs.py
python3 -B work/qa/test_provider.py
python3 -B work/qa/test_library.py
python3 -B work/qa/test_team_models.py
swiftc -module-cache-path "$trio_modules" work/src/Splits.swift work/qa/math.swift -o "$checks/math"
"$checks/math"
swiftc -module-cache-path "$trio_modules" work/src/{Placement,Splits}.swift work/qa/WindowTests.swift -o "$checks/placement"
"$checks/placement"
swiftc -target "$target" -swift-version 5 -module-cache-path "$trio_modules" -I "$trio_terminal" -L "$trio_terminal" -lSwiftTerm -D TRIO_TEST -parse-as-library work/src/*.swift work/qa/HoverTests.swift work/qa/WorkspaceTests.swift -o "$checks/hover"
"$checks/hover" "$checks"
print -r -- "Test files and rendered mode hints: $checks"

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
core=(Sources/Engine.swift Sources/Layout.swift)
swiftc -O "${core[@]}" Tests/EngineTests.swift -o .build/engine-tests
.build/engine-tests
swiftc "${core[@]}" Sources/Store.swift Tests/StoreTests.swift -o .build/store-tests
.build/store-tests
bash swiftterm.sh
files=()
for f in Sources/*.swift; do if [[ $f != Sources/main.swift ]]; then files+=("$f"); fi; done
swiftc -target "$(uname -m)-apple-macosx14.0" -whole-module-optimization -I .build/vendor -L .build/vendor -lSwiftTerm "${files[@]}" Tests/Embedded.swift -o .build/embedded
.build/embedded

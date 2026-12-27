#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
core=(Sources/Engine.swift Sources/Layout.swift)
swiftc -O "${core[@]}" Tests/EngineTests.swift -o .build/engine-tests
.build/engine-tests
swiftc "${core[@]}" Sources/{Store,Terminal}.swift Tests/StoreTests.swift -o .build/store-tests
.build/store-tests
python3 Tests/Scripts.py
swiftc "${core[@]}" Sources/{Store,Sidebar,Keys}.swift Tests/Preview.swift -o .build/preview
.build/preview

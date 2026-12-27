#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/TermSpace.iconset
swiftc -target "$(uname -m)-apple-macosx14.0" Sources/SpaceMark.swift Resources/Icon.swift -o .build/make-icon
.build/make-icon .build/TermSpace.iconset
iconutil -c icns .build/TermSpace.iconset -o Resources/TermSpace.icns

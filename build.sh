#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
bash swiftterm.sh
app=.build/TermSpace.app
mkdir -p "$app/Contents/"{MacOS,Resources}
swiftc -target "$(uname -m)-apple-macosx14.0" -swift-version 5 -O -I .build/vendor -L .build/vendor -lSwiftTerm -whole-module-optimization Sources/*.swift -o "$app/Contents/MacOS/TermSpace"
cp Resources/Info.plist "$app/Contents/"
cp LICENSE .build/vendor/SwiftTerm-LICENSE Resources/tmux.conf "$app/Contents/Resources/"
rm -f "$app/Contents/Resources/TermSpace.icns"
cp Resources/TermSpace.icns "$app/Contents/Resources/TermSpaceCat.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

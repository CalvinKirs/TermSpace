#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=.build/TermSpace.app
mkdir -p "$app/Contents/"{MacOS,Resources}
swiftc -target "$(uname -m)-apple-macosx14.0" -swift-version 5 -O -whole-module-optimization Sources/*.swift -o "$app/Contents/MacOS/TermSpace"
cp Resources/Info.plist "$app/Contents/"
cp Resources/tmux.conf "$app/Contents/Resources/"
if [[ -f Resources/TermSpace.icns ]]; then cp Resources/TermSpace.icns "$app/Contents/Resources/"; fi
codesign --force --sign - "$app"
codesign --verify --strict "$app"

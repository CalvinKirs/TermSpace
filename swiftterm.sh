#!/bin/bash
set -eu
cd "$(dirname "$0")"
root="$PWD/.build/vendor"
rev=2ac12e98beadedc67cd56e622285a38f369075b8
src="$root/SwiftTerm-$rev"
mkdir -p "$root"
if [[ ! -s "$root/term.tgz" ]]; then
  curl --retry 2 -fLsS "https://codeload.github.com/migueldeicaza/SwiftTerm/tar.gz/$rev" -o "$root/term.tgz"
fi
cd "$root"
echo '74d6ddfedc234daae0b2c72eb3ddbb93a6a9e058d21f3e69e7e070faff0114fa  term.tgz' | shasum -a 256 -c -
if [[ ! -d "$src" ]]; then tar -xzf term.tgz; fi
cp "$src/LICENSE" SwiftTerm-LICENSE
if [[ -s libSwiftTerm.a && -s SwiftTerm.swiftmodule && -f "$rev.ok" ]]; then exit; fi
swiftc -parse-as-library "$src"/Sources/SwiftTermBuildInfoGenerator/*.swift -o generator
SWIFTTERM_BUILD_TAG=v1.99.6 SWIFTTERM_BUILD_COMMIT="$rev" SWIFTTERM_BUILD_BRANCH=release SWIFTTERM_BUILD_DIRTY=false ./generator "$src" BuildInfo.swift Terminfo.swift
find "$src/Sources/SwiftTerm" -name '*.swift' > sources.list
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" -O -whole-module-optimization -num-threads 6 -parse-as-library -emit-library -static -emit-module -module-name SwiftTerm -o libSwiftTerm.a BuildInfo.swift Terminfo.swift @sources.list
touch "$rev.ok"

#!/bin/zsh
# run.sh <first> <last> [x]: builds the random lives and runs them. 300 take about a minute.
# Not a part of build.sh check: it takes too long there. Run it after a change to how chats are sorted.
set -e
cd "${0:A:h}/../.."
mkdir -p build
parts=(Sources/*.swift)
swiftc -Onone -wmo -num-threads 4 -target arm64-apple-macos26.0 ${parts:#Sources/App.swift} Tests/Lives/*.swift -o build/lives
./build/lives "$@"

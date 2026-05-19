#!/bin/zsh
cd "$(dirname "$0")" || exit 1
swift build || exit 1
.build/debug/mousedrives run

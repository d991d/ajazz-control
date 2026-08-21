#!/bin/bash
# One command, no inline comments — zsh does not strip `#` in interactive shells,
# which quietly turns a commented command line into garbage arguments.
set -e
cd "$(dirname "$0")/.."
echo "building…"
swift build -c release
echo
echo "built: $(pwd)/.build/release/ajazzctl"
echo
./.build/release/ajazzctl probe

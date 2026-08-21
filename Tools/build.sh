#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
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

#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl

echo "=============================================================="
echo " Does the 0xFF68 collection accept a screen packet?"
echo " First two packets only, traced."
echo "=============================================================="
$CTL screenping --usage-page 0xff68 --trace 2>&1 | head -30

echo
echo "=============================================================="
echo " Full pattern upload via 0xFF68. Watch the panel."
echo "=============================================================="
$CTL testpattern --transport ff68 --delay-ms 3

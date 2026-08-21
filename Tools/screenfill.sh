#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl

echo "=============================================================="
echo " Filling the panel with SOLID RED, via the 0xFF68 collection."
echo " macOS hijacks output reports on 0xFF13 but should not on"
echo " 0xFF68, which is not a keyboard-like collection."
echo "=============================================================="
$CTL screenfill red --transport ff68 --delay-ms 3
echo
echo "Look at the screen now, and keep looking - it should STAY red."
sleep 6
echo
echo "=============================================================="
echo " Now SOLID GREEN, same way. If red worked, this should follow."
echo "=============================================================="
$CTL screenfill green --transport ff68 --delay-ms 3
echo
echo "Did the panel go red, then green?"

#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl

echo "=============================================================="
echo " 1. A command we KNOW works, to see what SUCCESS looks like"
echo "    in the feature read-back. Backlight should go solid red."
echo "=============================================================="
$CTL rgb static --color red --brightness 5 --trace 2>&1
echo
echo "  ^ compare the FEATURE read-back lines: byte 3 is the status"
echo "    code the firmware returns when it ACCEPTS a packet."
sleep 2

echo
echo "=============================================================="
echo " 2. Same screen upload, but as FEATURE reports - the only"
echo "    transport that reaches this device. ~30s. Watch the panel."
echo "=============================================================="
$CTL testpattern --transport chunked-feature --no-ack --delay-ms 8

echo
$CTL rgb rotating --rainbow --brightness 5 >/dev/null 2>&1
echo "Backlight restored."

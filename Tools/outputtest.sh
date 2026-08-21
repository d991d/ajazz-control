#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl

echo "Does the firmware receive OUTPUT reports at all on macOS?"
echo "The backlight is the indicator. Watch it."
echo

echo "1/3  SOLID RED via feature reports (the path we know works)"
$CTL rgb static --color red --brightness 5 >/dev/null 2>&1
sleep 4

echo "2/3  SOLID BLUE via OUTPUT reports"
echo "     If it turns blue, output reports work and the screen problem is elsewhere."
echo "     If it stays red, output reports never reach the firmware - and that is"
echo "     exactly why the screen upload does nothing, because the vendor sends"
echo "     screen data as output reports."
$CTL rgb static --color blue --brightness 5 --via-output --trace 2>&1 | tail -12
sleep 5

echo
echo "3/3  restoring"
$CTL rgb rotating --rainbow --brightness 5 >/dev/null 2>&1
echo
echo "Did the backlight turn BLUE in step 2, or stay RED?"

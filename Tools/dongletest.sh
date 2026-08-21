#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl
D="--vid 0x0c45 --pid 0xfefe"

hold () { for i in $(seq "$1" -1 1); do printf "\r      %-40s %2ds " "$2" "$i"; sleep 1; done; printf "\r%56s\r" " "; }

echo "======================================================================"
echo " 1. What the dongle exposes"
echo "======================================================================"
$CTL probe --all 2>&1 | grep -A7 "0c45:fefe" || echo "  no 0c45:fefe device found - is the dongle plugged in and the"
echo

echo "======================================================================"
echo " 2. Does the CONTROL channel work over the dongle?"
echo "    Backlight should go RED."
echo "======================================================================"
$CTL rgb static --color red --brightness 5 $D --trace 2>&1 | tail -8
hold 6 "RED?"

echo "======================================================================"
echo " 3. The real question: do OUTPUT reports work over the dongle?"
echo "    Backlight should go BLUE if they do."
echo "======================================================================"
$CTL rgb static --color blue --brightness 5 $D --via-output --trace 2>&1 | tail -8
hold 8 "BLUE? or still RED?"

$CTL rgb rotating --rainbow --brightness 5 $D >/dev/null 2>&1
echo
echo "Did step 2 turn it RED, and did step 3 turn it BLUE?"

#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl

hold () { for i in $(seq "$1" -1 1); do printf "\r      %-40s %2ds " "$2" "$i"; sleep 1; done; printf "\r%56s\r" " "; }

echo "======================================================================"
echo "  Watch the BACKLIGHT. Testing output reports with the collection"
echo "  SEIZED, which takes it out of macOS's normal HID event routing."
echo "======================================================================"
echo

echo "  -> RED   (feature reports, known good)"
$CTL rgb static --color red --brightness 5 >/dev/null 2>&1
hold 5 "should be RED"

echo "  -> BLUE  (output reports on 0xFF13, SEIZED)"
$CTL rgb static --color blue --brightness 5 --via-output --seize --trace 2>&1 | head -10
hold 6 "BLUE? or still RED?"

echo "  -> RED again"
$CTL rgb static --color red --brightness 5 >/dev/null 2>&1
hold 5 "should be RED"

echo "  -> GREEN (output reports on 0xFF68, SEIZED)"
$CTL rgb static --color green --brightness 5 --via-output --usage-page 0xff68 --seize >/dev/null 2>&1
hold 6 "GREEN? or still RED?"

$CTL rgb rotating --rainbow --brightness 5 >/dev/null 2>&1
echo
echo "Which of the two attempts changed the colour, if either?"

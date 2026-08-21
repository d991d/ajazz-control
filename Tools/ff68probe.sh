#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl

hold () {   # hold <seconds> <label>
  for i in $(seq "$1" -1 1); do printf "\r      %-42s %2ds " "$2" "$i"; sleep 1; done
  printf "\r%60s\r" " "
}

echo "======================================================================"
echo "  Watch the KEYBOARD BACKLIGHT. Ignore the little screen this time."
echo "  It will go RED, then try BLUE, twice over."
echo "======================================================================"
echo

for round in 1 2; do
  echo "ROUND $round"

  echo "  -> RED   (feature reports on 0xFF13, the path we know works)"
  $CTL rgb static --color red --brightness 5 >/dev/null 2>&1
  hold 6 "should be RED now"

  echo "  -> BLUE  (output reports on 0xFF68, the path being tested)"
  $CTL rgb static --color blue --brightness 5 --via-output --usage-page 0xff68 >/dev/null 2>&1
  hold 6 "BLUE? or still RED?"
  echo
done

echo "restoring the rainbow default"
$CTL rgb rotating --rainbow --brightness 5 >/dev/null 2>&1
echo
echo "======================================================================"
echo "  Answer just this: did it ever go BLUE, or was it RED the whole time"
echo "  after the first change?"
echo "======================================================================"

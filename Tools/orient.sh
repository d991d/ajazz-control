#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl

echo "======================================================================"
echo "  Four orientations. We want EIGHT VERTICAL BANDS, left to right:"
echo "     red  orange  yellow  green  cyan  blue  magenta  white"
echo "  Note which letter gives that. 20 seconds to look at each."
echo "======================================================================"
echo

run () {
  echo "----------------------------------------------------------------------"
  echo "  [$1]  $2"
  echo "----------------------------------------------------------------------"
  shift 2
  $CTL screenruler "$@" 2>&1 | grep -E "as seen|save|Committed|Not committed"
  echo "  >>> LOOK NOW"
  sleep 20
  echo
}

run A "counter-clockwise, 135x240 buffer" --rotate counterClockwise
run B "no rotation, 240x135 buffer"       --rotate none --width 240 --height 135
run C "no rotation, 240x135, no header"   --rotate none --width 240 --height 135 --header-bytes 0
run D "clockwise, 135x240, no header"     --rotate clockwise --header-bytes 0

echo "Which letter gave vertical bands, red on the left?"

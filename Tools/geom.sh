#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl

echo "======================================================================"
echo "  WANTED: eight vertical bands, ONCE across the screen,"
echo "  left to right: red orange yellow green cyan blue magenta white"
echo "  Note which letter gives that. ~25s each."
echo "======================================================================"
echo

try () {
  echo "----------------------------------------------------------------------"
  echo "  [$1]  $2"
  echo "----------------------------------------------------------------------"
  shift 2
  $CTL screenruler "$@" 2>&1 | grep -E "frame\(s\)|chunks acknowledged|save"
  echo "  >>> LOOK NOW"
  sleep 22
  echo
}

try A "120 x 270"            --width 120 --height 270
try B "270 x 120"            --width 270 --height 120
try C "180 x 180"            --width 180 --height 180
try D "480 x 135 (2x bytes)" --width 480 --height 135

echo "Which letter showed the bands once, cleanly?"

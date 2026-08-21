#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl

echo "======================================================================"
echo "  WANTED: ONE whole picture."
echo "  red top-left, green top-right, blue bottom-left, yellow bottom-right,"
echo "  a white F, and an arrow pointing right."
echo "======================================================================"
echo
for r in columnInterleave columnInterleaveSwapped; do
  echo "----------------------------------------------------------------------"
  echo "  $r"
  echo "----------------------------------------------------------------------"
  $CTL screen orient-test.png --rotate $r 2>&1 | grep -E "as seen|acknowledged|save|Committed"
  echo "  >>> LOOK NOW"
  sleep 22
  echo
done
echo "Either of those a single whole picture?"

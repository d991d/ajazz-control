#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl

echo "======================================================================"
echo "  WANTED: ONE picture - red top-left, green top-right, blue"
echo "  bottom-left, yellow bottom-right, white F, arrow pointing right."
echo "======================================================================"
echo
for r in stackedHalves stackedHalvesSwapped interleavedHalves; do
  echo "----------------------------------------------------------------------"
  echo "  $r"
  echo "----------------------------------------------------------------------"
  $CTL screen orient-test.png --rotate $r 2>&1 | grep -E "as seen|acknowledged|save"
  echo "  >>> LOOK NOW"
  sleep 20
  echo
done
echo "Which one showed a single, whole picture?"

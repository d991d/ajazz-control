#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl

echo "======================================================================"
echo "  Sweeping the frame-format byte in the 04 72 config packet."
echo "  WANTED: ONE whole picture - coloured corners, white F, arrow right."
echo "  Note which number gives that (or which looks least doubled)."
echo "======================================================================"
echo
for c in 0 1 2 3 4 5; do
  echo "----------------------------------------------------------------------"
  echo "  cfg = $c"
  echo "----------------------------------------------------------------------"
  $CTL screen orient-test.png --cfg $c --width 240 --height 135 2>&1 \
      | grep -E "config 04 72|acknowledged|save"
  echo "  >>> LOOK NOW"
  sleep 18
  echo
done
echo "Which cfg value looked closest to a single whole picture?"

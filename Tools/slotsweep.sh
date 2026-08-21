#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl

echo "======================================================================"
echo "  Solid RED into each screen slot in turn."
echo "  After EACH one, press the knob to cycle through the screen pages"
echo "  and look for a red page."
echo "======================================================================"
echo

for slot in 0 1 2; do
  echo "----------------------------------------------------------------------"
  echo "  SLOT $slot"
  echo "----------------------------------------------------------------------"
  $CTL screenfill red --lcd $slot 2>&1 | grep -E "start accepted|save|Committed|Not committed"
  echo "  >>> now press the knob through every page. Any red?"
  sleep 12
  echo
done

#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl

echo "======================================================================"
echo "  WATCH THE KEYBOARD SCREEN. It shows its own LOADING percentage."
echo "  Four attempts at increasing pacing. Note how far each one gets."
echo "======================================================================"
echo

for d in 4 15 40 100; do
  echo "----------------------------------------------------------------------"
  echo "  ${d} ms between blocks"
  echo "----------------------------------------------------------------------"
  $CTL screenfill red --transport split --delay-ms $d 2>&1 | grep -E "control on|data on|save|blocks"
  echo "  ^ what percentage did the panel reach?"
  sleep 6
  echo
done

echo "Which pacing got furthest, and did any reach 100%?"

#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
# Build, then re-run the queries using input reports instead of feature reads.
cd "$(dirname "$0")/.."
CTL=./.build/release/ajazzctl
LOG=diag2.txt

echo "building…"
if ! swift build -c release 2>build_errors.txt; then
  echo "BUILD FAILED — see build_errors.txt"
  cat build_errors.txt
  exit 1
fi
echo "build ok"
echo

{
  echo "=============================================================="
  echo " ajazzctl diagnostics #2 — $(date)"
  echo "=============================================================="
  echo
  echo "########## firmware (input report) ##########"
  $CTL firmware --trace 2>&1
  echo
  echo "########## battery (input report) ##########"
  $CTL battery --trace 2>&1
} > "$LOG" 2>&1

cat "$LOG"

echo
echo "=============================================================="
echo "  NOW: for the next 15 seconds, TURN THE KNOB and PRESS a few"
echo "  keys, and press the knob in to change the screen page."
echo "=============================================================="
echo
$CTL listen --seconds 15 2>&1 | tee -a "$LOG"

echo
echo "Wrote $(pwd)/$LOG"

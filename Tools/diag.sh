#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
# Runs the full diagnostic set and writes everything to diag.txt.
# Nothing to copy or paste — the log is read directly from the project folder.
cd "$(dirname "$0")/.."
CTL=./.build/release/ajazzctl
LOG=diag.txt

{
  echo "=============================================================="
  echo " ajazzctl diagnostics — $(date)"
  echo "=============================================================="

  echo
  echo "########## 1. probe ##########"
  $CTL probe 2>&1

  echo
  echo "########## 2. HID report descriptor (0xFF13) ##########"
  $CTL descriptor 2>&1

  echo
  echo "########## 3. HID report descriptor (0xFF68 bulk) ##########"
  $CTL descriptor --usage-page 0xff68 2>&1

  echo
  echo "########## 4. firmware version (expects a reply) ##########"
  $CTL firmware --trace 2>&1

  echo
  echo "########## 5. battery (expects a reply) ##########"
  $CTL battery --trace 2>&1

  echo
  echo "########## 6. time sync ##########"
  $CTL time --trace 2>&1

  echo
  echo "########## 7. lighting: solid red, full brightness ##########"
  echo "WATCH THE KEYBOARD. If the backlight turns solid red, RGB works."
  $CTL rgb static --color red --brightness 5 --trace 2>&1
  sleep 3

  echo
  echo "########## 8. lighting: back to the firmware default ##########"
  $CTL rgb rotating --rainbow --brightness 5 --trace 2>&1

  echo
  echo "########## done ##########"
} > "$LOG" 2>&1

echo "Wrote $(pwd)/$LOG"
echo
echo "Step 7 flashes the backlight solid red for 3 seconds, then restores it."
echo "Tell Claude whether you saw that happen."

#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
#
# The dongle's vendor collections declare INPUT and OUTPUT reports and no
# FEATURE report at all:
#
#   0xFF59   06 59 ff 09 61 a1 01 ... 95 40 ... 81 02 ... 95 40 ... 91 02 c0
#            64-byte Input (81 02) and 64-byte Output (91 02). No 0xB1 anywhere.
#   0xFF60   the same shape with 95 20 — 32-byte reports.
#
# Every control command we send over the cable is a FEATURE report, which is why
# the first sweep changed nothing: there is no feature pipe on this link to send
# it down. This retries the same commands as OUTPUT reports.
#
# 0xFF59 is the interesting one: 64 bytes matches our payload exactly.
set -e
cd "$(dirname "$0")/.."

CTL=.build/release/ajazzctl
[ -x "$CTL" ] || { echo "building…"; swift build -c release --product ajazzctl >/dev/null; }

hold () { for i in $(seq "$1" -1 1); do printf "\r      %-44s %2ds " "$2" "$i"; sleep 1; done; printf "\r%60s\r" " "; }

for page in 0xff59 0xff60; do
  D="--vid 0x0c45 --pid 0xfefe --usage-page $page --via-output"

  echo "======================================================================"
  echo " $page — as OUTPUT reports"
  echo "======================================================================"

  echo "--- backlight to RED ---"
  $CTL rgb static --color red --brightness 5 $D 2>&1 | tail -2 || true
  hold 6 "RED?"

  echo "--- backlight to GREEN ---"
  $CTL rgb static --color green --brightness 5 $D 2>&1 | tail -2 || true
  hold 6 "GREEN?"

  echo "--- anything coming back on the input pipe? ---"
  $CTL listen --seconds 3 $D 2>&1 | tail -6 || echo "  nothing"
  echo
done

cat <<'DONE'
======================================================================
 What to report
======================================================================
  Did either page change the backlight this time?

  If 0xff59 did: the dongle carries the protocol, it just needs output
  reports instead of feature reports, and wireless support is a small
  change.

  If neither did: the channel exists but wants different packets. The
  vendor's own software has separate wireless framings — macros go out
  as 0x0B 0x1C rather than 0x09 0x1C, and the clock carries an extra
  0x0C 0x10 — so the opcodes themselves differ over 2.4 GHz, and
  working them out is a bigger job than a flag change.
DONE

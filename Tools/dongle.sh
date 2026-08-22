#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
#
# Can the 2.4 GHz dongle carry configuration, or only typing?
#
# The earlier attempt at this answered nothing because it was pointed at
# 0c45:fefe, which turned out to be the *Bluetooth* identity. This one finds the
# device for itself and reports what it actually sees.
#
#   1. UNPLUG THE USB-C CABLE
#   2. slide the keyboard's switch to 2.4G
#   3. plug the dongle in
#   4. ./Tools/dongle.sh
set -e
cd "$(dirname "$0")/.."

CTL=.build/release/ajazzctl
[ -x "$CTL" ] || { echo "building…"; swift build -c release --product ajazzctl >/dev/null; }

hold () { for i in $(seq "$1" -1 1); do printf "\r      %-44s %2ds " "$2" "$i"; sleep 1; done; printf "\r%60s\r" " "; }

echo "======================================================================"
echo " 1. Is the cable really out?"
echo "======================================================================"
CABLE=$(ioreg -p IOUSB -w0 -l 2>/dev/null | grep -c '"USB Product Name" = "AK980' || true)
DONGLE_USB=$(ioreg -p IOUSB -w0 -l 2>/dev/null | grep -ciE '"USB Vendor Name" = "(SONiX|Microdia)"' || true)
echo "  USB devices naming themselves AK980: $CABLE"
echo "  Sonix/Microdia devices on the bus:   $DONGLE_USB"
if [ "$CABLE" -gt 0 ]; then
  echo
  echo "  NOTE: something is still calling itself AK980 over USB. If the cable"
  echo "  is genuinely unplugged, then this IS the dongle presenting the"
  echo "  keyboard's identity — which is itself worth knowing."
fi
echo

echo "======================================================================"
echo " 2. What HID collections exist right now"
echo "======================================================================"
hidutil list --matching '{}' 2>/dev/null | awk 'NR==1 || $1 == "0xc45"'
echo
echo "  Usage page 65299 = 0xFF13 = the control channel (lighting, clock, keys)"
echo "  Usage page 65384 = 0xFF68 = the bulk channel   (the screen)"
echo "  Usage page 1 usage 6      = plain typing, ignores every config command"
echo

# Any page at 0xFF00 or above is vendor-defined. Looking for the *wired*
# numbers was the mistake that made an earlier run of this report failure: over
# the dongle the keyboard renumbers them, and 0xFF59/0xFF60 are just as much a
# vendor channel as 0xFF13/0xFF68 are.
CANDIDATES=$(hidutil list --matching '{}' 2>/dev/null \
  | awk '$1 == "0xc45" && $4+0 >= 65280 {print $2 ":" $4}' | sort -u)

if [ -z "$CANDIDATES" ]; then
  cat <<'NOPE'
======================================================================
 VERDICT: no vendor channel over this link.
======================================================================
Nothing at usage page 0xFF00 or above, so there is no channel to send
commands down. Over this connection the keyboard is a plain keyboard.
That is the firmware's decision about what to expose, and no software on
the Mac can change it.
NOPE
  exit 0
fi

echo "  Vendor collections found:"
for entry in $CANDIDATES; do
  pid=${entry%%:*}; page=${entry##*:}
  printf "    product %-8s usage page %s (0x%X)\n" "$pid" "$page" "$page"
done
echo

for entry in $CANDIDATES; do
  pid=${entry%%:*}
  page=${entry##*:}
  hexpage=$(printf "0x%x" "$page")
  D="--vid 0x0c45 --pid $pid --usage-page $hexpage"

  echo "======================================================================"
  echo " Testing usage page $hexpage"
  echo "======================================================================"

  echo "--- report descriptor ---"
  $CTL descriptor $D 2>&1 | head -20 || echo "  could not read it"
  echo

  echo "--- firmware query ---"
  $CTL firmware $D 2>&1 | tail -3 || echo "  no answer"
  echo

  echo "--- lighting: the backlight should go RED ---"
  $CTL rgb static --color red --brightness 5 $D 2>&1 | tail -3 || true
  hold 6 "RED on page $hexpage?"

  echo "--- lighting: and now GREEN, to be sure it was not a coincidence ---"
  $CTL rgb static --color green --brightness 5 $D 2>&1 | tail -3 || true
  hold 6 "GREEN on page $hexpage?"
  echo
done

cat <<'DONE'

======================================================================
 What to report back
======================================================================
  For each usage page tested: did the backlight actually change to RED,
  and then to GREEN?

  Two colour changes in a row rule out coincidence — a single red could
  just be whatever the keyboard was already doing.

  Whichever page moves the lights is the control channel, and lighting,
  clock, key remapping and settings can all run wirelessly through it.
  The other page is then almost certainly the bulk channel for the
  screen, which is the harder question: 4 KB blocks with a per-block
  acknowledgement is a lot to ask of a radio link.
DONE

#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
# Zero-dependency identification of the AK980 V2 on macOS.
# Nothing to install — every tool here ships with the OS.
#
#   chmod +x Tools/identify.sh && ./Tools/identify.sh
#
# Run it once per connection mode. The keyboard presents a DIFFERENT USB/HID
# identity over USB-C, over the 2.4 GHz dongle, and over Bluetooth, and the
# vendor control channel is not exposed on all of them.

echo "=============================================================="
echo " AK980 identification — $(date)"
echo " macOS $(sw_vers -productVersion) on $(uname -m)"
echo "=============================================================="
echo

echo "--- HID collections, vendor-defined first ---------------------"
echo "    (usage page >= 65280 / 0xFF00 means a vendor collection —"
echo "     that is the control channel we need. Usage page 1 usage 6"
echo "     is just the boot keyboard and ignores every config command.)"
echo
hidutil list --matching '{}' 2>/dev/null | awk '
  NR == 1 { header = $0; next }
  { line[NR] = $0; page[NR] = $4 + 0 }
  END {
    print header
    for (i = 2; i <= NR; i++) if (page[i] >= 65280) print line[i]
    print ""
    print "--- everything else ---"
    for (i = 2; i <= NR; i++) if (page[i] < 65280) print line[i]
  }'
echo

echo "--- Anything that looks like the keyboard ---------------------"
hidutil list --matching '{}' 2>/dev/null | grep -i 'ak980\|ajazz\|0xc45\|0x3151' || \
  echo "  none — is the keyboard powered on and paired/plugged?"
echo

echo "--- Connection mode ------------------------------------------"
if hidutil list --matching '{}' 2>/dev/null | grep -qi 'ak980.*USB'; then
  echo "  USB: yes"
else
  echo "  USB: NO — the keyboard is not on the wired/dongle interface."
  echo "  The vendor control channel is almost certainly only present over"
  echo "  USB-C or the 2.4 GHz dongle. Bluetooth exposes the boot keyboard only."
fi
echo

echo "--- USB tree (AJAZZ / Sonix / Microdia) -----------------------"
# ioreg rather than system_profiler: SPUSBDataType is slow, and on Apple
# silicon it sometimes returns nothing at all for devices ioreg lists happily.
ioreg -p IOUSB -w0 -l 2>/dev/null \
  | grep -E '"(USB Product Name|USB Vendor Name|idProduct|idVendor|USB Serial Number)"' \
  | sed 's/^ *//' \
  || echo "  could not read the USB bus"
echo
echo "  (An AK980 on the cable appears here as its own USB device. If the only"
echo "   thing listed is a receiver, the link is the 2.4 GHz dongle.)"
echo

echo "--- Bluetooth ------------------------------------------------"
system_profiler SPBluetoothDataType 2>/dev/null | grep -iB2 -A8 'ak980\|ajazz' || \
  echo "  nothing paired that matched"

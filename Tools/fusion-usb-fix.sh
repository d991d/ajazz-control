#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
# Allow VMware Fusion to pass HID devices (keyboards) through to a guest.
#
#   ./Tools/fusion-usb-fix.sh                     search your home folder
#   ./Tools/fusion-usb-fix.sh /path/to/VM.vmwarevm   or point it at a bundle
#   ./Tools/fusion-usb-fix.sh /Volumes/MyDrives/VMs  or a folder of VMs
#
# Fusion claims keyboards for the host by default, so an AJAZZ keyboard never
# appears in Windows and the vendor software has nothing to talk to. These three
# settings override that. Backs up every file it touches.
#
# THE VM MUST BE FULLY SHUT DOWN (not suspended) before running this.
# Written for bash 3.2, which is what macOS ships.

SEARCH_ROOT="${1:-$HOME}"

echo "Searching for VMware virtual machines under:"
echo "   $SEARCH_ROOT"
echo

if [ ! -e "$SEARCH_ROOT" ]; then
  echo "That path does not exist. Check the spelling, and remember to quote it"
  echo "if it contains spaces."
  exit 1
fi

if [ -f "$SEARCH_ROOT" ]; then
  LIST="$SEARCH_ROOT"
else
  LIST=$(find "$SEARCH_ROOT" -name "*.vmx" -not -path "*/Library/Caches/*" 2>/dev/null)
fi

if [ -z "$LIST" ]; then
  echo "No .vmx files found there."
  echo
  echo "A Fusion VM is a bundle: the .vmx lives inside the .vmwarevm folder."
  echo "Try pointing this script at the folder that contains your VMs, e.g."
  echo "    ./Tools/fusion-usb-fix.sh /Volumes/MyDrives/VMs"
  exit 1
fi

COUNT=$(printf '%s\n' "$LIST" | wc -l | tr -d ' ')
echo "Found $COUNT virtual machine(s):"
printf '%s\n' "$LIST" | sed 's/^/   /'
echo

STAMP=$(date +%Y%m%d-%H%M%S)

printf '%s\n' "$LIST" | while IFS= read -r f; do
  [ -f "$f" ] || continue
  echo "--- $(basename "$f") ---"
  if cp "$f" "$f.backup-$STAMP" 2>/dev/null; then
    echo "   backup   $(basename "$f").backup-$STAMP"
  else
    echo "   WARNING  could not write a backup — is the drive read-only?"
  fi
  for setting in usb.generic.allowHID usb.generic.allowLastHID usb.quirks.allowHID; do
    if grep -q "^$setting" "$f" 2>/dev/null; then
      sed -i '' "s|^$setting.*|$setting = \"TRUE\"|" "$f" && echo "   updated  $setting"
    else
      printf '%s = "TRUE"\n' "$setting" >> "$f" && echo "   added    $setting"
    fi
  done
  echo
done

echo "Done."
echo
echo "Now start the VM. Once Windows is up:"
echo "   Virtual Machine menu -> USB & Bluetooth -> connect 'AK980 PRO'"

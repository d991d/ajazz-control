#!/bin/bash
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl
echo
echo "Watch the keyboard. Each step should now be SOLID, not animated."
echo
for c in red green blue white; do
  echo "  solid $c …"
  $CTL rgb static --color $c --brightness 5 >/dev/null 2>&1
  sleep 3
done
echo "  breathing purple (this one SHOULD animate) …"
$CTL rgb breath --color purple --brightness 5 --speed 3 >/dev/null 2>&1
sleep 4
echo "  back to the rainbow default …"
$CTL rgb rotating --rainbow --brightness 5 >/dev/null 2>&1
echo
echo "Did you see four solid colours, then a breathing purple?"

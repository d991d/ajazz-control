#!/bin/bash
cd "$(dirname "$0")/.."
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
CTL=./.build/release/ajazzctl

echo
$CTL clockprobe
echo
echo "=============================================================="
echo "  LOOK AT THE KEYBOARD SCREEN NOW."
echo "  It should read  2021/02/03  04:05"
echo "  Restoring the real time in 25 seconds."
echo "=============================================================="
for i in $(seq 25 -1 1); do printf "\r  %2ds " "$i"; sleep 1; done
printf "\r        \n"
$CTL time >/dev/null 2>&1
echo "Real time restored."

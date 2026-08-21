#!/bin/bash
cd "$(dirname "$0")/.."
echo "building…"
swift build -c release 2>build_errors.txt || { echo "BUILD FAILED:"; cat build_errors.txt; exit 1; }
echo "build ok"
echo
./.build/release/ajazzctl timetest 2>&1 | tee timetest.txt

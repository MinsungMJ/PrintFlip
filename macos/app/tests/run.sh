#!/bin/bash
# Builds and runs the app's non-UI tests. Needs swiftc and clang++ (SWIFT_BIN may name their folder).
set -euo pipefail
APP=$(cd "$(dirname "$0")/.." && pwd)
[ -z "${SWIFT_BIN:-}" ] || PATH=$SWIFT_BIN:$PATH
# The app's own text is English only.
if find "$APP/Sources" "$APP/bridge" "$APP/Info.plist" -type f -exec perl -CSD -ne 'print "$ARGV: $_" if /\p{Hangul}/' {} + | grep .; then
  echo "FAILED: Korean text in the app" >&2
  exit 1
fi
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
clang++ -std=c++17 -c "$APP/../../layout/src/layout.cpp" -I"$APP/../../layout/include" -o "$OUT/layout.o"
clang++ -std=c++17 -c "$APP/bridge/vprint_c.cpp" -I"$APP/../../layout/include" -o "$OUT/bridge.o"
case $(uname -s) in Darwin) CXXLIB=-lc++ ;; *) CXXLIB=-lstdc++ ;; esac
swiftc -swift-version 5 -parse-as-library -I "$APP/bridge" "$APP"/Sources/Core/*.swift \
  "$APP/tests/CoreTests.swift" "$OUT/layout.o" "$OUT/bridge.o" $CXXLIB -o "$OUT/tests"
"$OUT/tests"

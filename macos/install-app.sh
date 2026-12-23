#!/bin/bash
# Builds PrintFlip.app, tests it, and copies it to the Applications folder.
# Needs the Xcode Command Line Tools and the repository's layout folder. No sudo.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/config.sh"

[ "$(uname -s)" = Darwin ] || die "This script builds the macOS app, so run it on a Mac."
[ "$(id -u)" -ne 0 ] || die "Run this without sudo."
xcode-select -p >/dev/null 2>&1 || {
  xcode-select --install || true
  die "Install the Command Line Tools in the window that opened, then run this again."
}
LAYOUT=$HERE/../layout
[ -f "$LAYOUT/src/layout.cpp" ] || die "The layout folder must be next to the macos folder."
# The app was called vPrinter up to version 0.2.1.
for name in PrintFlip vPrinter; do
  if pgrep -xq "$name"; then die "$name is running. Quit it, then run this again."; fi
done

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
APP=$WORK/PrintFlip.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
TARGET=$(uname -m)-apple-macosx13.0

echo "==> Compiling"
for source in "$LAYOUT/src/layout.cpp" "$HERE/app/bridge/vprint_c.cpp"; do
  xcrun clang++ -std=c++17 -O2 -target "$TARGET" -I"$LAYOUT/include" -c "$source" \
    -o "$WORK/$(basename "$source" .cpp).o"
done
xcrun swiftc -swift-version 5 -O -target "$TARGET" -parse-as-library -module-name PrintFlip \
  -I "$HERE/app/bridge" "$HERE"/app/Sources/Core/*.swift "$HERE"/app/Sources/App/*.swift \
  "$WORK/layout.o" "$WORK/vprint_c.o" -lc++ -o "$APP/Contents/MacOS/PrintFlip"
cp "$HERE/app/Info.plist" "$APP/Contents/"
iconutil -c icns "$HERE/app/icon/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"

echo "==> Checking"
"$APP/Contents/MacOS/PrintFlip" --self-test || die "The app did not draw the test pages correctly, so it was not installed."

DEST=/Applications
[ -w "$DEST" ] || DEST=$HOME/Applications
mkdir -p "$DEST"
rm -rf "$DEST/PrintFlip.app"
cp -R "$APP" "$DEST/"
echo "Installed $DEST/PrintFlip.app"
if "$DEST/PrintFlip.app/Contents/MacOS/PrintFlip" --add-to-print-menu; then
  echo "Added \"Open in PrintFlip\" to the PDF menu of print dialogs."
else
  echo "NOTE: The app works, but it could not be added to the PDF menu of print dialogs."
fi
for old in /Applications/vPrinter.app "$HOME/Applications/vPrinter.app"; do
  if grep -qs '<string>vprinter.app</string>' "$old/Contents/Info.plist"; then
    rm -rf "$old" && echo "Removed the old $old" || echo "NOTE: Could not remove the old $old"
  fi
done
rm -f "$HOME/Library/PDF Services/vPrinter에서 열기"
open "$DEST/PrintFlip.app"

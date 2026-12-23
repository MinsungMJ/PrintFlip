#!/bin/bash
# Builds the driver if needed, installs it, and adds the printer if it is connected.
# Run without sudo; it asks for the password when it installs.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/config.sh"
PKG=$HERE/dist/vPrinter-G1910-$PKG_VERSION-$(uname -m).pkg
[ -f "$PKG" ] || bash "$HERE/build.sh"
echo "==> Installing (enter your Mac password if asked)"
sudo installer -pkg "$PKG" -target /
if lpstat -v 2>/dev/null | grep -q 'usb://Canon/G1010'; then
  echo "The printer is ready. Print from any app with Command-P."
else
  echo "The driver is installed, but no G1910 was found on USB."
  echo "Connect it, turn it on, and run this again:  bash \"$HERE/install.sh\""
fi

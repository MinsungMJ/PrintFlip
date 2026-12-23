#!/bin/bash
# Removes the driver and the printer that uses it. Run with sudo.
set -euo pipefail
. "$(cd "$(dirname "$0")" && pwd)/config.sh"
[ "$(id -u)" -eq 0 ] || die "Run this with sudo."
lpstat -v Canon_G1910 >/dev/null 2>&1 && lpadmin -x Canon_G1910
rm -f "$PPD_DEST"
rm -rf "$PREFIX"
pkgutil --forget "$PKG_ID" >/dev/null 2>&1 || true
echo "Removed the G1910 driver."

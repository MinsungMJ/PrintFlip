#!/bin/bash
# Removes PrintFlip.app and its item in the PDF menu of print dialogs. No sudo.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/config.sh"
[ "$(id -u)" -ne 0 ] || die "Run this without sudo."
if pgrep -xq PrintFlip; then die "PrintFlip is running. Quit it, then run this again."; fi
rm -f "$HOME/Library/PDF Services/Open in PrintFlip"
rm -rf /Applications/PrintFlip.app "$HOME/Applications/PrintFlip.app"
echo "Removed PrintFlip.app."

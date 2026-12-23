#!/bin/bash
# Builds the Canon PIXMA G1910 driver package on a Mac: downloads Gutenprint,
# verifies it, compiles the CUPS filter, tests it, and writes dist/*.pkg.
# Needs the Xcode Command Line Tools. Does not need sudo.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/config.sh"

[ "$(uname -s)" = Darwin ] || die "This script builds the macOS driver, so run it on a Mac."
[ "$(id -u)" -ne 0 ] || die "Run this without sudo."
xcode-select -p >/dev/null 2>&1 || {
  xcode-select --install || true
  die "Install the Command Line Tools in the window that opened, then run this again."
}
SDK=$(xcrun --show-sdk-path)
for h in cups/raster.h cups/ppd.h; do
  [ -f "$SDK/usr/include/$h" ] || die "$h is missing from the macOS SDK ($SDK)."
done

# Fixed folder without spaces: Gutenprint's build cannot handle spaces in paths.
WORK=$HOME/Library/Caches/vprinter-build
case $WORK in *" "*) die "The build folder must not contain spaces: $WORK" ;; esac
SRC=$WORK/src STAGE=$WORK/stage P=$WORK/payload LOG=$WORK/build.log
mkdir -p "$WORK"
: > "$LOG"
trap 'rc=$?; [ $rc -eq 0 ] || { echo "--- last lines of $LOG"; tail -30 "$LOG"; } >&2' EXIT

# Keep the environment from changing the build.
unset CFLAGS CPPFLAGS LDFLAGS LIBS CPATH C_INCLUDE_PATH LIBRARY_PATH \
      PKG_CONFIG_PATH PKG_CONFIG_LIBDIR STP_DATA_PATH STP_MODULE_PATH
export LC_ALL=C MACOSX_DEPLOYMENT_TARGET=13.0

TAR=$WORK/gutenprint-$GP_VERSION.tar.xz
verified() { [ -f "$1" ] && echo "$GP_SHA256  $1" | shasum -a 256 -c - >/dev/null 2>&1; }
if ! verified "$TAR"; then
  echo "==> Downloading Gutenprint $GP_VERSION"
  for url in $GP_URLS; do
    if curl -fL --proto '=https' --connect-timeout 20 --retry 2 -sS -o "$TAR.part" "$url" \
       && verified "$TAR.part"; then
      mv "$TAR.part" "$TAR"; break
    fi
    echo "    $url failed or did not match the expected checksum"
  done
fi
verified "$TAR" || die "Could not download a Gutenprint archive with the expected checksum."

echo "==> Compiling (log: $LOG)"
rm -rf "$SRC" "$STAGE" "$P"
mkdir -p "$SRC"
tar -xf "$TAR" -C "$SRC" --strip-components 1
patch -d "$SRC" -p1 < "$HERE/gutenprint-g1910.patch" >> "$LOG" 2>&1 || die "The G1910 patch does not apply to Gutenprint $GP_VERSION."

# Only the filter is built, and it needs no pkg-config packages.
printf '#!/bin/sh\ncase $1 in --version) echo 0.29.2;; --atleast-pkgconfig-version) ;; *) exit 1;; esac\n' > "$WORK/pkg-config"
chmod 755 "$WORK/pkg-config"
CUPS_CONFIG=$(command -v cups-config || true)
if [ -z "$CUPS_CONFIG" ]; then
  CUPS_CONFIG=$WORK/cups-config
  cat > "$CUPS_CONFIG" <<'STUB'
#!/bin/sh
case " $* " in
  *" --version "*)    echo 2.3.4 ;;
  *" --libs "*)       echo -lcups ;;
  *" --serverbin "*)  echo /usr/libexec/cups ;;
  *" --datadir "*)    echo /usr/share/cups ;;
  *" --serverroot "*) echo /private/etc/cups ;;
esac
STUB
  chmod 755 "$CUPS_CONFIG"
fi

cd "$SRC"
# _DARWIN_C_SOURCE: the build asks for strict POSIX, which hides types the CUPS headers use.
CFLAGS="-O2 -D_DARWIN_C_SOURCE" PKG_CONFIG=$WORK/pkg-config ./configure \
  --prefix="$PREFIX" --with-cups=/usr --with-cups-config="$CUPS_CONFIG" \
  --enable-static --disable-shared --with-modules=static --disable-nls \
  --disable-libgutenprintui2 --without-gimp2 --without-readline --disable-escputil \
  --disable-test --disable-testpattern --disable-samples --disable-cups-ppds \
  --disable-dependency-tracking >> "$LOG" 2>&1
JOBS=$(sysctl -n hw.ncpu)
for target in include src/main src/xml; do make -j"$JOBS" -C "$target" >> "$LOG" 2>&1; done
make -j"$JOBS" -C src/cups "$FILTER" >> "$LOG" 2>&1
make -C src/xml install DESTDIR="$STAGE" >> "$LOG" 2>&1
cd "$HERE"

echo "==> Assembling"
# The package holds only our own folder; postinstall copies the PPD into the shared one.
mkdir -p "$P/filter" "$P/share" "$P/doc"
cp "$SRC/src/cups/$FILTER" "$P/filter/"
cp -R "$STAGE$PREFIX/share/gutenprint" "$P/share/"
cp "$HERE/$PPD_NAME" "$HERE/uninstall.sh" "$HERE/config.sh" "$P/"
cp "$SRC/COPYING" "$HERE/gutenprint-g1910.patch" "$P/doc/"
printf 'Built from Gutenprint %s with gutenprint-g1910.patch\n%s\nSHA-256 %s\n' "$GP_VERSION" "$GP_URLS" "$GP_SHA256" > "$P/doc/SOURCE.txt"
chmod -R u=rwX,go=rX "$P"
chmod 755 "$P/filter/$FILTER" "$P/uninstall.sh"

echo "==> Checking"
# Anything outside the system would be missing on another Mac.
if otool -L "$P/filter/$FILTER" | tail -n +2 | grep -vE '^[[:space:]]+(/usr/lib/|/System/Library/)'; then
  die "The filter needs the non-system libraries listed above."
fi
codesign --verify "$P/filter/$FILTER" 2>> "$LOG" || codesign --force --sign - "$P/filter/$FILTER" 2>> "$LOG"
if command -v cupstestppd >/dev/null; then
  cupstestppd -W translations -I filters "$P/$PPD_NAME" >> "$LOG" 2>&1 || die "The PPD did not pass cupstestppd."
fi
cc -O2 -Wno-deprecated-declarations -o "$WORK/testraster" "$HERE/testraster.c" -lcups >> "$LOG" 2>&1
"$WORK/testraster" > "$WORK/test.ras"
STP_DATA_PATH=$P/share/gutenprint/5.3/xml PPD=$P/$PPD_NAME \
  "$P/filter/$FILTER" 1 test test 1 "" "$WORK/test.ras" > "$WORK/test.prn" 2>> "$LOG" || die "The filter failed on the test page."
sh "$HERE/check-output.sh" "$WORK/test.prn" || die "The filter's output for the test page is wrong."

echo "==> Packaging"
mkdir -p "$HERE/dist"
PKG=$HERE/dist/vPrinter-G1910-$PKG_VERSION-$(uname -m).pkg
rm -f "$PKG"
pkgbuild --root "$P" --scripts "$HERE/pkg-scripts" --identifier "$PKG_ID" --version "$PKG_VERSION" \
  --ownership recommended --install-location "$PREFIX" "$PKG" >> "$LOG" 2>&1
echo "Built $PKG"

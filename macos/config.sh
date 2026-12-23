# Shared by build.sh, install.sh and uninstall.sh. The PPD contains PREFIX too.
GP_VERSION=5.3.5
GP_SHA256=f5a9f47de28530b1ae2069cfbc647a9a641baeeabe809bb0ef2b3ec5b9668d70
GP_URLS="https://downloads.sourceforge.net/project/gimp-print/gutenprint-5.3/$GP_VERSION/gutenprint-$GP_VERSION.tar.xz
https://ftp.osuosl.org/pub/blfs/conglomeration/gutenprint/gutenprint-$GP_VERSION.tar.xz"
PKG_VERSION=0.2.1
PKG_ID=vprinter.driver.g1910
PREFIX=/Library/Printers/vPrinter
PPD_NAME=Canon-PIXMA-G1910.ppd
PPD_DEST=/Library/Printers/PPDs/Contents/Resources/$PPD_NAME
FILTER=rastertogutenprint.5.3
# Use Apple's tools only, so Homebrew does not leak into the build.
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
die() { echo "ERROR: $*" >&2; exit 1; }

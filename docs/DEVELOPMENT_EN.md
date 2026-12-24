# Developer notes

[🇰🇷 | 한국어](DEVELOPMENT.md)

The [README](../README.md) covers installation and use. [PLAN.md](PLAN.md) (in Korean) records how the project was developed and what is left to do. [slow-printing.md](slow-printing.md) (in Korean) describes why printing used to be slow and how that was fixed.

- macOS driver for the G1910: `macos/`
- PrintFlip, the macOS app: `macos/app/`. It was called vPrinter up to version 0.2.1. The driver folder and package keep that name so that nobody has to reinstall the driver.
- Layout library and the `vprint` command line tool: `layout/`, `cli/`

## macOS driver

`macos/install.sh` downloads the Gutenprint source, verifies its checksum, builds and checks the driver, and installs it in `/Library/Printers/vPrinter`.
To build only the package, run `bash macos/build.sh`. The result is in `macos/dist/`.

## macOS app

The `macos/` and `layout/` folders must be next to each other. `macos/install-app.sh` also removes the old vPrinter app and its menu item if they are there.
The menu item in print dialogs is an alias of the app in `~/Library/PDF Services`.

`bash macos/app/tests/run.sh` tests everything except the user interface. It needs `swiftc` and `clang++`, and also runs on Linux.
To change the icon, edit the SVG files in `macos/app/icon/` and run `make-iconset.sh`, which needs Google Chrome.

## License

The project is under GPL-3.0-or-later. The patch and the PPD are derived from Gutenprint and are under GPL-2.0-or-later, so they can be contributed back to Gutenprint as they are. When you change either of them, also update the modification date inside the file (GPLv2, section 2a). qpdf, which `vprint` uses, is under Apache-2.0.

## Building vprint

```bash
# Ubuntu/Debian
sudo apt install build-essential cmake pkg-config libqpdf-dev
# macOS
brew install cmake pkg-config qpdf

cmake -S . -B build && cmake --build build
```

The tests also need Ghostscript, poppler and Python with Pillow.

```bash
ctest --test-dir build -j8 --output-on-failure
```

## Using vprint

The help and messages of `vprint` are in Korean.

```bash
vprint --nup 4 --border -o out.pdf in.pdf        # 4 pages per sheet
vprint --poster 2x2 -o out.pdf in.pdf            # poster on 4 sheets
vprint --poster a2 -o out.pdf in.pdf             # A2 poster
vprint --duplex long -o out.pdf in.pdf           # out-front.pdf, out-back.pdf
vprint --duplex long --nup 2 -d PRINTER in.pdf   # prints fronts, asks you to reload, prints backs
```

`-d` takes a normal CUPS queue that accepts PDF. Do not use a raw queue: the printer would receive the PDF file itself instead of print data.

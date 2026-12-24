# PrintFlip

[🇰🇷 | 한국어](README_KR.md)

<img src="macos/app/icon/AppIcon.iconset/icon_128x128.png" width="96" alt="PrintFlip icon">

**Use the Windows-only Canon PIXMA G1910 on your Mac, and print double-sided, several pages per sheet, or posters.**

> **Unofficial project.** PrintFlip is a personal project. It is not made, endorsed or supported by Canon. It comes without any warranty, so use it at your own risk.

PrintFlip comes in two parts. You can install both or only one.

| Part | What it does |
|---|---|
| **G1910 driver** | Adds the printer to macOS, so you can print from your Mac apps with ⌘P. |
| **PrintFlip app** | Opens a PDF, shows how it will look on paper, and prints it with the layout you choose. |

## What you can print

- **Double-sided by hand:** the app prints the fronts, shows you how to turn the paper over, then prints the backs.
- **Several pages on one sheet:** 2, 4, 6, 8, 9 or 16.
- **Posters:** one page spread over up to 10 × 10 sheets, or enlarged to A3, A2, A1 or A0.
- **Reprints after a paper jam:** choose only the sides and sheets that went wrong.

## Supported printers and systems

| | Supported | Tested on paper |
|---|---|---|
| **Driver** | Canon PIXMA G1910, connected by USB | G1910 with plain A4 paper: color, black and white, high quality |
| **App** | Any printer already added to your Mac; paper sizes A4 and Letter | Canon PIXMA G1910 with A4 |
| **macOS** | 13 or later | macOS 27.3.1 on a Mac mini (M4) |

Good to know:

- **Photo paper** can be selected but has not been tested. Printing directly from PowerPoint works; other office apps have not been tested.
- **Intel Macs** and macOS versions other than 27.3.1 have not been tested.
- **Other Canon G series printers** are not supported by the driver. The G1010 reports the same USB name as the G1910, so the installer may add it too, but this has not been tested.
- **Linux** has no G1910 printing yet. Only the `vprint` command, which rearranges PDF pages, works there. See the [developer notes](docs/DEVELOPMENT.md) (in Korean).
- **Windows** is not supported. Use Canon's own driver there.

## Install

You need an internet connection and Apple's free Command Line Tools. If they are missing, the installer opens a window to install them. When that finishes, run the same command again.

### 1. Download

On this page, choose **Code → Download ZIP** and unzip it. Then open **Terminal** and go to the folder:

```bash
cd ~/Downloads/PrintFlip-main
```

### 2. Install the G1910 driver

Skip this step if you only want the app for another printer.

Connect the printer by USB, turn it on, and run:

```bash
bash macos/install.sh
```

Enter your Mac password when asked. The driver is built on your Mac, so the first installation can take a while. When it is done, **Canon G1910** appears in your list of printers.

### 3. Install the PrintFlip app

```bash
bash macos/install-app.sh
```

PrintFlip opens when it is ready. You will find it in your Applications folder.

## Use

### Print normally

Press **⌘P** in any app and choose **Canon G1910**.

### Print with PrintFlip

1. Open PrintFlip and drop a PDF on the window.
2. Under **Layout**, choose **Single**, **Multi-page** or **Poster**. The preview shows every sheet.
3. Choose your printer, check the paper size, and click **Print**.

To keep the result as a file instead, click **Save as PDF…**.

### Send a document from another app

In the print dialog, open the **PDF** menu and choose **Open in PrintFlip**. Chrome shows its own print window first, so open the system print dialog from there.

### Print double-sided

1. Under **Double-sided (manual)**, choose **Flip on long edge** to turn pages like a book, or **Flip on short edge** to turn them like a wall calendar.
2. Click **Print** and wait until all fronts have come out.
3. Turn the paper over and reload it as the pictures show. They are drawn for printers with a rear tray, like the G1910.
4. Click **Continue with Backs**.

Try a short document first.

### Put a poster together

From the second column and row on, cut along the gray lines at the left and top. Then glue each sheet over its neighbor.

## If something goes wrong

| Problem | What to do |
|---|---|
| The printer was not found | Check the USB cable and the power, then run `bash macos/install.sh` again. |
| The job disappears and no paper comes out | In the print dialog, set the paper type to **Plain Paper**. The printer drops jobs with settings it does not know, without an error. |
| Dark text or colors look pale | In the print dialog, set **Print Quality** to **High (plain paper)**, or in PrintFlip set **Quality** to **High**. It prints darker but more slowly. Save it as a preset in the print dialog to use it again. |
| The backs are upside down | Choose the other **Flip on … edge** setting. |
| Paper jammed while printing double-sided | Set **Sides** and **Sheets** to what is missing and print again. |
| "Open in PrintFlip" is missing | Run `bash macos/install-app.sh` again. |

## Update or remove

To update, download the new version and run the installers again.

To remove the app:

```bash
bash macos/uninstall-app.sh
```

To remove the driver and the printer:

```bash
sudo bash /Library/Printers/vPrinter/uninstall.sh
```

## Questions and problems

Open an [issue](https://github.com/MinsungMJ/PrintFlip/issues) and include your printer, your macOS version, the app you printed from, and what came out. Do not attach private documents. This is a spare-time project with one test printer, so answers and support for other models are not guaranteed.

## About

The driver is based on [Gutenprint](https://gimp-print.sourceforge.io/), which the installer downloads and adjusts for the G1910. Canon and PIXMA are trademarks of Canon Inc. and are used here only to say which printer is supported.

Building and testing are described in the [developer notes](docs/DEVELOPMENT.md) (in Korean).

## License

Copyright (C) 2026 MinsungMJ

PrintFlip is free software under the [GNU General Public License, version 3](LICENSE) or later. The changes to Gutenprint (`macos/gutenprint-g1910.patch`) and the printer description (`macos/Canon-PIXMA-G1910.ppd`) are derived from Gutenprint and are under the [GNU General Public License, version 2](LICENSES/GPL-2.0.txt) or later.

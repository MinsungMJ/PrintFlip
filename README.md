# vPrinterServer

Windows만 지원하는 프린터를 macOS와 Linux에서 쓰기 위한 도구. 첫 대상은 Canon PIXMA G1910이다.
전체 계획과 진행 상황은 [docs/PLAN.md](docs/PLAN.md)에 있다.

- G1910용 macOS 드라이버: `macos/`. macOS 27.3.1(M4)에서 일반 용지 컬러, 흑백, 고품질 출력을 확인했다. 사진 용지는 아직 확인 전이다.
- macOS 앱 PrintFlip: `macos/app/`. 0.2.1까지의 이름은 vPrinter였다.
- 레이아웃 명령줄 도구: `vprint`

## macOS 드라이버 설치

Xcode Command Line Tools가 필요하다. 없으면 스크립트가 설치 창을 연다.
프린터를 USB로 연결하고 켠 다음 터미널에서 실행한다. `sudo`는 붙이지 않는다.

```bash
bash macos/install.sh
```

Gutenprint 소스를 내려받아 체크섬을 확인하고, 빌드와 자체 검사를 거쳐 설치한 뒤 `Canon G1910` 프린터를 추가한다.
설치 위치는 `/Library/Printers/vPrinter`다. 제거할 때는 다음을 실행한다.

```bash
sudo bash /Library/Printers/vPrinter/uninstall.sh
```

패키지만 만들려면 `bash macos/build.sh`를 실행한다. 결과는 `macos/dist/`에 생긴다.

## macOS 앱 설치

PrintFlip은 PDF를 미리 보면서 모아찍기, 포스터, 수동 양면을 골라 인쇄하는 앱이다. 화면은 영어다. macOS 27.3.1(M4)에서 수동 양면, 2×2 포스터, 4쪽 모아찍기 출력을 확인했다. 여러 장을 찍을 때 매우 느려지던 문제는 드라이버 0.2.1에서 해결했다.
드라이버와 마찬가지로 Command Line Tools만 있으면 된다. `macos/`와 `layout/` 폴더가 나란히 있어야 한다.

```bash
bash macos/install-app.sh
```

예전 vPrinter 앱과 그 메뉴 항목이 있으면 함께 지운다. 드라이버는 그대로 쓴다.

설치하면 다른 앱의 인쇄창에서도 문서를 보낼 수 있다. 인쇄창 아래쪽 PDF 메뉴에서 "Open in PrintFlip"을 고른다. Chrome처럼 자체 인쇄창을 쓰는 앱에서는 먼저 시스템 인쇄창을 연다.
메뉴 항목은 `~/Library/PDF Services`에 있는 앱 별칭이다. 앱과 메뉴 항목은 함께 제거한다.

```bash
bash macos/uninstall-app.sh
```

화면을 뺀 로직은 `bash macos/app/tests/run.sh`로 시험한다. `swiftc`와 `clang++`가 필요하고 Linux에서도 된다.
아이콘은 `macos/app/icon/`의 SVG를 고친 뒤 `make-iconset.sh`로 다시 만든다. Google Chrome이 필요하다.

## vprint 빌드

```bash
# Ubuntu/Debian
sudo apt install build-essential cmake pkg-config libqpdf-dev
# macOS
brew install cmake pkg-config qpdf

cmake -S . -B build && cmake --build build
```

테스트에는 Ghostscript, poppler, Python Pillow도 필요하다.

```bash
ctest --test-dir build -j8 --output-on-failure
```

## 사용 예

```bash
vprint --nup 4 --border -o out.pdf in.pdf      # 한 장에 4쪽
vprint --poster 2x2 -o out.pdf in.pdf          # 4장으로 나눈 포스터
vprint --poster a2 -o out.pdf in.pdf           # A2 크기 포스터
vprint --duplex long -o out.pdf in.pdf         # out-front.pdf, out-back.pdf
vprint --duplex long --nup 2 -d 프린터 in.pdf  # 앞면 출력, 안내, 뒷면 출력
```

`-d`에는 PDF를 받는 일반 CUPS 큐를 지정한다. raw 큐를 지정하면 PDF 원문이 프린터로 전송되므로 쓰면 안 된다.

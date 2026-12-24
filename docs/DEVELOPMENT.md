# 개발자 문서

설치와 사용법은 [README](../README_KR.md)에, 개발 과정과 남은 일은 [PLAN.md](PLAN.md)에 있다. 인쇄가 느리던 문제의 조사 기록은 [slow-printing.md](slow-printing.md)에 있다.

- G1910용 macOS 드라이버: `macos/`
- macOS 앱 PrintFlip: `macos/app/`. 0.2.1까지의 이름은 vPrinter였다. 드라이버 폴더와 패키지는 이미 설치한 사람이 다시 설치하지 않도록 이 이름을 계속 쓴다.
- 레이아웃 라이브러리와 명령줄 도구 `vprint`: `layout/`, `cli/`

## macOS 드라이버

`macos/install.sh`는 Gutenprint 소스를 내려받아 체크섬을 확인하고, 빌드와 자체 검사를 거쳐 설치한다. 설치 위치는 `/Library/Printers/vPrinter`다.
패키지만 만들려면 `bash macos/build.sh`를 실행한다. 결과는 `macos/dist/`에 생긴다.

## macOS 앱

`macos/`와 `layout/` 폴더가 나란히 있어야 한다. `macos/install-app.sh`는 예전 vPrinter 앱과 그 메뉴 항목이 있으면 함께 지운다.
인쇄창의 메뉴 항목은 `~/Library/PDF Services`에 있는 앱 별칭이다.

화면을 뺀 로직은 `bash macos/app/tests/run.sh`로 시험한다. `swiftc`와 `clang++`가 필요하고 Linux에서도 된다.
아이콘은 `macos/app/icon/`의 SVG를 고친 뒤 `make-iconset.sh`로 다시 만든다. Google Chrome이 필요하다.

## 라이선스

프로젝트는 GPL-3.0-or-later다. Gutenprint에서 나온 패치와 PPD는 GPL-2.0-or-later라서 Gutenprint에 그대로 기여할 수 있다. 이 둘을 고칠 때는 파일 안의 수정 날짜도 고친다(GPLv2 2조 a항). `vprint`가 쓰는 qpdf는 Apache-2.0이다.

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

## vprint 사용 예

```bash
vprint --nup 4 --border -o out.pdf in.pdf      # 한 장에 4쪽
vprint --poster 2x2 -o out.pdf in.pdf          # 4장으로 나눈 포스터
vprint --poster a2 -o out.pdf in.pdf           # A2 크기 포스터
vprint --duplex long -o out.pdf in.pdf         # out-front.pdf, out-back.pdf
vprint --duplex long --nup 2 -d 프린터 in.pdf  # 앞면 출력, 안내, 뒷면 출력
```

`-d`에는 PDF를 받는 일반 CUPS 큐를 지정한다. raw 큐를 지정하면 PDF 원문이 프린터로 전송되므로 쓰면 안 된다.

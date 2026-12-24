# PrintFlip

[🇺🇸 | English](README.md)

<img src="macos/app/icon/AppIcon.iconset/icon_128x128.png" width="96" alt="PrintFlip 아이콘">

**Windows만 지원하는 Canon PIXMA G1910을 Mac에서 쓰고, 양면, 모아찍기, 포스터로 인쇄하세요.**

> **비공식 프로젝트입니다.** PrintFlip은 개인이 만든 프로젝트이며, Canon이 만들거나 보증하거나 지원하지 않습니다. 어떠한 보증도 없으니 사용에 따른 책임은 사용자에게 있습니다.

PrintFlip은 두 부분으로 되어 있습니다. 둘 다 설치해도 되고 하나만 설치해도 됩니다.

| 구성 | 하는 일 |
|---|---|
| **G1910 드라이버** | macOS에 프린터를 추가합니다. Mac 앱에서 ⌘P로 인쇄할 수 있습니다. |
| **PrintFlip 앱** | PDF를 열어 종이에 나올 모습을 미리 보여 주고, 고른 방식으로 인쇄합니다. |

## 할 수 있는 인쇄

- **수동 양면:** 앞면을 모두 인쇄한 뒤 용지를 뒤집는 방법을 그림으로 알려 주고, 이어서 뒷면을 인쇄합니다.
- **모아찍기:** 한 장에 2, 4, 6, 8, 9, 16쪽을 넣습니다.
- **포스터:** 한 쪽을 최대 가로 10장 × 세로 10장으로 나누거나 A3, A2, A1, A0 크기로 확대합니다.
- **용지가 걸렸을 때 다시 인쇄:** 잘못 나온 면과 용지만 골라 인쇄합니다.

## 지원하는 프린터와 환경

| | 지원 | 종이로 확인한 환경 |
|---|---|---|
| **드라이버** | USB로 연결한 Canon PIXMA G1910 | G1910, A4 일반 용지: 컬러, 흑백, 고품질 |
| **앱** | Mac에 이미 추가된 모든 프린터. 용지는 A4와 Letter | Canon PIXMA G1910, A4 |
| **macOS** | 13 이상 | Mac mini(M4)의 macOS 27.3.1 |

알아 두세요.

- **사진 용지**는 고를 수 있지만 아직 확인하지 않았습니다. PowerPoint에서 바로 인쇄하는 것은 확인했고, 다른 오피스 앱은 확인 전입니다.
- **Intel Mac**과 27.3.1이 아닌 macOS에서는 확인하지 않았습니다.
- **다른 Canon G 시리즈 프린터**는 드라이버가 지원하지 않습니다. G1010은 USB 이름이 G1910과 같아서 설치될 수 있지만, 확인하지 않았습니다.
- **Linux**에서는 아직 G1910으로 인쇄할 수 없습니다. PDF의 쪽 배치를 바꾸는 `vprint` 명령만 쓸 수 있습니다. [개발자 문서](docs/DEVELOPMENT.md)를 참고하세요.
- **Windows**는 지원하지 않습니다. Canon의 드라이버를 쓰세요.

## 설치

인터넷 연결과 Apple이 무료로 제공하는 Command Line Tools가 필요합니다. 없으면 설치 창이 자동으로 열립니다. 그 설치가 끝나면 같은 명령을 다시 실행하세요.

### 1. 내려받기

이 페이지에서 **Code → Download ZIP**을 눌러 내려받고 압축을 풉니다. 그다음 **터미널**을 열어 폴더로 이동합니다.

```bash
cd ~/Downloads/PrintFlip-main
```

### 2. G1910 드라이버 설치

다른 프린터에서 앱만 쓰려면 이 단계는 건너뛰세요.

프린터를 USB로 연결하고 전원을 켠 다음 실행합니다.

```bash
bash macos/install.sh
```

암호를 물으면 Mac 로그인 암호를 입력합니다. 드라이버를 Mac에서 직접 만들기 때문에 처음에는 시간이 걸릴 수 있습니다. 끝나면 프린터 목록에 **Canon G1910**이 나타납니다.

### 3. PrintFlip 앱 설치

```bash
bash macos/install-app.sh
```

설치가 끝나면 PrintFlip이 열립니다. 다음부터는 응용 프로그램 폴더에서 열 수 있습니다.

## 사용법

앱 화면은 영어입니다. 아래에서는 화면에 보이는 이름을 그대로 적었습니다.

### 평소처럼 인쇄하기

어느 앱에서든 **⌘P**를 누르고 **Canon G1910**을 고릅니다.

### PrintFlip으로 인쇄하기

1. PrintFlip을 열고 PDF를 창으로 끌어다 놓습니다.
2. **Layout**에서 **Single**(한 쪽씩), **Multi-page**(모아찍기), **Poster**(포스터) 중 하나를 고릅니다. 용지마다 어떻게 나올지 미리 볼 수 있습니다.
3. 프린터와 용지 크기를 확인하고 **Print**를 누릅니다.

인쇄하지 않고 파일로 남기려면 **Save as PDF…**를 누릅니다.

### 다른 앱에서 문서 보내기

인쇄창의 **PDF** 메뉴에서 **Open in PrintFlip**을 고릅니다. Chrome은 자체 인쇄창을 먼저 보여 주므로, 거기서 시스템 인쇄창을 연 다음 고르세요.

### 양면으로 인쇄하기

1. **Double-sided (manual)**에서 넘기는 방향을 고릅니다. 책처럼 옆으로 넘기려면 **Flip on long edge**, 벽걸이 달력처럼 위로 넘기려면 **Flip on short edge**입니다.
2. **Print**를 누르고 앞면이 모두 나올 때까지 기다립니다.
3. 화면의 그림대로 용지를 뒤집어 다시 넣습니다. 그림은 G1910처럼 뒤쪽에 용지를 넣는 프린터에 맞춘 것입니다.
4. **Continue with Backs**를 누릅니다.

처음에는 짧은 문서로 시험해 보세요.

### 포스터 붙이기

둘째 열과 둘째 행부터는 왼쪽과 위쪽의 회색 선을 따라 자릅니다. 그다음 옆 장 위에 겹쳐 붙입니다.

## 문제가 생기면

| 증상 | 해결 방법 |
|---|---|
| 프린터를 찾지 못함 | USB 케이블과 전원을 확인하고 `bash macos/install.sh`를 다시 실행합니다. |
| 작업은 사라졌는데 종이가 나오지 않음 | 인쇄창에서 용지 종류를 **Plain Paper**(일반 용지)로 바꿉니다. 이 프린터는 모르는 설정을 받으면 오류 표시 없이 작업을 버립니다. |
| 짙은 글자나 색이 흐리게 나옴 | 인쇄창에서 **Print Quality**를 **High (plain paper)**로, PrintFlip에서는 **Quality**를 **High**로 바꿉니다. 더 진하지만 느립니다. 인쇄창에서 프리셋으로 저장하면 다시 쓰기 쉽습니다. |
| 뒷면이 거꾸로 나옴 | **Flip on long edge**와 **Flip on short edge** 중 다른 쪽을 고릅니다. |
| 양면 인쇄 중 용지가 걸림 | **Sides**와 **Sheets**에서 빠진 부분만 골라 다시 인쇄합니다. |
| "Open in PrintFlip"이 보이지 않음 | `bash macos/install-app.sh`를 다시 실행합니다. |

## 업데이트와 제거

업데이트하려면 새 버전을 내려받아 설치 명령을 다시 실행합니다.

앱 제거:

```bash
bash macos/uninstall-app.sh
```

드라이버와 프린터 제거:

```bash
sudo bash /Library/Printers/vPrinter/uninstall.sh
```

## 문의와 문제 신고

[Issues](https://github.com/MinsungMJ/PrintFlip/issues)에 프린터 이름, macOS 버전, 인쇄한 앱, 나온 결과를 적어 주세요. 개인적인 문서는 첨부하지 마세요. 프린터 한 대로 틈틈이 하는 프로젝트라 답변이나 다른 기종 지원은 약속드리기 어렵습니다.

## 정보

드라이버는 [Gutenprint](https://gimp-print.sourceforge.io/)를 바탕으로 합니다. 설치할 때 내려받아 G1910에 맞게 고칩니다. Canon과 PIXMA는 Canon Inc.의 상표이며, 지원하는 프린터를 알리려고만 썼습니다.

빌드와 시험 방법은 [개발자 문서](docs/DEVELOPMENT.md)에 있습니다.

## 라이선스

Copyright (C) 2026 MinsungMJ

PrintFlip은 [GNU 일반 공중 사용 허가서(GPL) 버전 3](LICENSE) 또는 그 이후 버전을 따르는 자유 소프트웨어입니다. Gutenprint를 고친 내용(`macos/gutenprint-g1910.patch`)과 프린터 설정 파일(`macos/Canon-PIXMA-G1910.ppd`)은 Gutenprint에서 나온 것이라 [GPL 버전 2](LICENSES/GPL-2.0.txt) 또는 그 이후 버전을 따릅니다.

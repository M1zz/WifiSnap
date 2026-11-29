#!/bin/sh
# 맥 스토어 스크린샷 원본을 언어마다 찍는다 → docs/screenshots/raw/<언어>/mac-*.png
# 제목을 얹은 제출본(2880×1800)은 scripts/make_marketing_screenshots.py --mac 이 만든다.
#
# 사용법:
#   xcodebuild -scheme WifiSnap -destination 'platform=macOS' -configuration Debug -derivedDataPath build/mac build
#   sh scripts/capture_mac_screenshots.sh build/mac/Build/Products/Debug/WifiSnap.app [언어 ...]
#   - Debug 빌드여야 한다(ScreenshotMode 는 DEBUG 에만 있다). 예시 와이파이를 심고 장면을 바로 연다:
#       mac-menu  메뉴 막대 판을 보통 창에 → mac-01-menu.png (제목 막대는 잘라 낸다)
#       mac-print 큰 QR 창 + 인쇄될 안내판 그림 → mac-02-qr.png · mac-03-poster.png
#       (mac-qr 은 QR 창만 연다)
#   - ⚠️ 이 Mac 의 마이파이 저장 목록이 예시 데이터로 바뀐다(맥 앱 컨테이너).
#   - 레티나 화면에서 찍는다. 터미널에 '화면 기록' 권한이 있어야 한다.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$1"; shift
LANGS="$*"
[ -n "$LANGS" ] || LANGS="ko en en-GB zh-Hans zh-Hant ja ru es de fr it pt-BR th vi cs da el fi id nb nl pl sv tr ar"
WAIT="${WAIT:-6}"
TMP="$HOME/Library/Containers/com.leeo.wifisnap/Data/tmp"

locale_of() {
  case "$1" in
    ko) echo ko_KR ;; en) echo en_US ;; en-GB) echo en_GB ;; zh-Hans) echo zh_CN ;; zh-Hant) echo zh_TW ;;
    ja) echo ja_JP ;; ru) echo ru_RU ;; es) echo es_ES ;; de) echo de_DE ;; fr) echo fr_FR ;; it) echo it_IT ;;
    pt-BR) echo pt_BR ;; th) echo th_TH ;; vi) echo vi_VN ;; cs) echo cs_CZ ;; da) echo da_DK ;;
    el) echo el_GR ;; fi) echo fi_FI ;; id) echo id_ID ;; nb) echo nb_NO ;; nl) echo nl_NL ;; pl) echo pl_PL ;;
    sv) echo sv_SE ;; tr) echo tr_TR ;; ar) echo ar_SA ;; *) echo "$1" ;;
  esac
}

# 그 프로세스의 보통 창(층 0) 번호
window_of() {
  python3 - "$1" <<'EOF'
import sys, Quartz
pid = int(sys.argv[1])
ids = [w['kCGWindowNumber'] for w in Quartz.CGWindowListCopyWindowInfo(Quartz.kCGWindowListOptionOnScreenOnly, Quartz.kCGNullWindowID)
       if w.get('kCGWindowOwnerPID') == pid and w.get('kCGWindowLayer', 0) == 0]
print(ids[0] if ids else "")
EOF
}

launch() { # 언어 장면
  pkill -x WifiSnap 2>/dev/null || true; sleep 1
  # 아랍어: 아랍어 맥처럼 오른쪽에서 왼쪽으로 (실행 인자로 언어만 바꾸면 화면이 뒤집히지 않는다)
  rtl=""; [ "$1" = ar ] && rtl="-AppleTextDirection YES -NSForceRightToLeftWritingDirection YES"
  open -n "$APP" --args -ScreenshotScene "$2" -AppleLanguages "($1)" -AppleLocale "$(locale_of "$1")" $rtl
  sleep "$WAIT"
  pgrep -nx WifiSnap
}

for lang in $LANGS; do
  echo "── $lang"
  OUT="$ROOT/docs/screenshots/raw/$lang"; mkdir -p "$OUT"

  pid=$(launch "$lang" mac-menu)
  screencapture -x -o -l "$(window_of "$pid")" "$OUT/mac-01-menu.png"
  # 제목 막대(32pt = 64px)와 그 밑 선을 잘라 메뉴 막대 판만 남긴다
  python3 -c "import sys; from PIL import Image; p=sys.argv[1]; im=Image.open(p); im.crop((0,66,im.width,im.height)).save(p)" "$OUT/mac-01-menu.png"
  echo "  $OUT/mac-01-menu.png"

  rm -f "$TMP/screenshot-poster.png"
  pid=$(launch "$lang" mac-print)
  screencapture -x -o -l "$(window_of "$pid")" "$OUT/mac-02-qr.png"
  echo "  $OUT/mac-02-qr.png"
  cp "$TMP/screenshot-poster.png" "$OUT/mac-03-poster.png"
  echo "  $OUT/mac-03-poster.png"
done
pkill -x WifiSnap 2>/dev/null || true

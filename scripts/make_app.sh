#!/bin/bash
# 맥용 앱 번들 만들기: dist/kampala-반주앱.app
# 사용: scripts/make_app.sh  (코드 저장소 루트에서)
# - 릴리스 빌드 실행 파일 + SwiftPM 음원 묶음(Accomp_AccompCore.bundle, GeneralUser GS 포함)을 앱 안에 넣는다
# - 추가 음원(YDP·TOH 등)은 앱에 넣지 않음: ~/Library/Application Support/AccompMac/SoundBanks/ 에서 읽음(TOH는 재배포 금지)
# - 서명: 이 맥에서 실행용 임시 서명(ad-hoc). 다른 맥에 주면 첫 실행 때 "확인되지 않은 개발자" 경고가 남(우클릭 → 열기)
set -euo pipefail
cd "$(dirname "$0")/.."
NAME="kampala-반주앱"
APP="dist/$NAME.app"
swift build -c release
BIN=$(swift build -c release --show-bin-path)
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/AccompMac" "$APP/Contents/MacOS/AccompMac"
cp -R "$BIN/Accomp_AccompCore.bundle" "$APP/Contents/Resources/"
# 아이콘: assets/AppIcon.png(1024px)가 있으면 icns로 바꿔 넣음
ICON_KEY=""
if [ -f assets/AppIcon.png ]; then
  SET="$(mktemp -d)/AppIcon.iconset"; mkdir -p "$SET"
  for s in 16 32 128 256 512; do
    sips -z $s $s assets/AppIcon.png --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) assets/AppIcon.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"
  ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string>"
fi
VERSION="0.$(date +%Y%m%d)"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>local.accomp.mac</string>
  <key>CFBundleExecutable</key><string>AccompMac</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
  <key>NSHighResolutionCapable</key><true/>
  $ICON_KEY
</dict>
</plist>
PLIST
codesign --force --deep --sign - "$APP"
echo "만듦: $APP ($(du -sh "$APP" | cut -f1))"

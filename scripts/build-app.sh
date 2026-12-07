#!/bin/zsh
# يبني راصد ويغلّفه في تطبيق: build/Rasid.app
#   ./scripts/build-app.sh            ← بناء فقط
#   ./scripts/build-app.sh --install  ← ثم نسخه إلى مجلد التطبيقات وتشغيله
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build -c release
APP=build/Rasid.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Rasid "$APP/Contents/MacOS/Rasid"
ditto Xcode/Fonts "$APP/Contents/Resources/Fonts"
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.rasid.app</string>
  <key>CFBundleName</key><string>Rasid</string>
  <key>CFBundleDisplayName</key><string>راصد</string>
  <key>CFBundleExecutable</key><string>Rasid</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.2</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleDevelopmentRegion</key><string>ar</string>
  <key>ATSApplicationFontsPath</key><string>Fonts</string>
  <key>NSHumanReadableCopyright</key><string>يقرأ من واجهات النظام مباشرة — لا شبكة ولا جمع بيانات</string>
</dict></plist>
PLIST
# توقيع محلي بمتطلّب ثابت (المعرّف فقط) حتى تبقى الإعدادات وإذن الإشعارات مع كل إعادة بناء.
# قبل النشر العام: يُستبدل بتوقيع Developer ID من Apple.
codesign --force --sign - -r='designated => identifier "local.rasid.app"' "$APP"
echo "تم البناء: $PWD/$APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Rasid || true
  sleep 1
  DEST="/Applications"
  mkdir -p "$DEST"
  rm -rf "$DEST/Rasid.app"
  ditto "$APP" "$DEST/Rasid.app"
  open "$DEST/Rasid.app"
  echo "ثُبّت في: $DEST/Rasid.app"
fi

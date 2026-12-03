#!/bin/zsh
# يبني راصد مع الودجت عبر Xcode (توقيع بحساب المطوّر — الودجت لا يعمل بالتوقيع المحلي).
# للبناء بحسابك: غيّر DEVELOPMENT_TEAM في project.yml ومعرّف المجموعة في project.yml وSources/RasidCore/WidgetData.swift.
#   ./scripts/build-xcode.sh            ← بناء فقط
#   ./scripts/build-xcode.sh --install  ← ثم تثبيته في «YD Tools» وتشغيله
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodegen generate --quiet
xcodebuild -project Rasid.xcodeproj -scheme Rasid -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath build/xc -allowProvisioningUpdates build -quiet
APP=build/xc/Build/Products/Release/Rasid.app
codesign --verify --deep --strict "$APP"
echo "تم البناء: $PWD/$APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Rasid || true
  sleep 1
  DEST="/Applications"
  rm -rf "$DEST/Rasid.app"
  ditto "$APP" "$DEST/Rasid.app"
  open "$DEST/Rasid.app"
  echo "ثُبّت في: $DEST/Rasid.app"
fi

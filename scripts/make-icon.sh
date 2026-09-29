#!/bin/zsh
# يرسم أيقونة التطبيق من الكود (Rasid --render-icon) ثم يحوّلها إلى Resources/AppIcon.icns
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build -c release
mkdir -p Resources/AppIcon.iconset
.build/release/Rasid --render-icon Resources/AppIcon-1024.png
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/AppIcon-1024.png --out "Resources/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  d=$((s*2))
  sips -z $d $d Resources/AppIcon-1024.png --out "Resources/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns
echo "الأيقونة: Resources/AppIcon.icns"

#!/bin/zsh
# Mochi (app próprio, 03/12): Spotlight ⌘Espaço + clipboard ⌥V. ./build.sh → /Applications/Mochi.app
set -e
cd "$(dirname "$0")"
swift build -c release
# monta fora de Documents (o file provider gruda FinderInfo e quebra a assinatura)
APP="$HOME/Library/Caches/mochi-build/Mochi.app"; mkdir -p "$(dirname "$APP")"
rm -rf "$APP"; mkdir -p "$APP"/Contents/MacOS "$APP"/Contents/Resources
cp .build/release/Mochi "$APP"/Contents/MacOS/Mochi
# ícone = adesivo Liquid Glass (Adesivo --render originals/override-mochi.png icons/mochi-liquid.png liquidSticker)
if [ ! -f build/AppIcon.icns ] || [ icons/mochi-liquid.png -nt build/AppIcon.icns ]; then
  S=build/AppIcon.iconset; rm -rf $S; mkdir -p $S
  for s in 16 32 128 256 512; do sips -z $s $s icons/mochi-liquid.png --out $S/icon_${s}x${s}.png >/dev/null; d=$((s*2)); sips -z $d $d icons/mochi-liquid.png --out $S/icon_${s}x${s}@2x.png >/dev/null; done
  iconutil -c icns $S -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP"/Contents/Resources/AppIcon.icns
cat > "$APP"/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Mochi</string>
  <key>CFBundleDisplayName</key><string>Mochi</string>
  <key>CFBundleIdentifier</key><string>dev.kevyn.mochi</string>
  <key>CFBundleExecutable</key><string>Mochi</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>$(date +%Y%m%d%H%M)</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>O Mochi liga e desliga o modo escuro.</string>
</dict></plist>
PL
xattr -cr "$APP"
if security find-identity -p codesigning 2>/dev/null | grep -q "Kevyn Dev"; then
  codesign --force --deep -s "Kevyn Dev" "$APP"
else
  codesign --force --deep -s - "$APP"
fi
# o Mochi antigo (fork do Vorssaint) vai pra Lixeira uma vez só
if [ -d /Applications/Mochi.app ] && [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' /Applications/Mochi.app/Contents/Info.plist)" = "com.vorssaint.utils.dev" ]; then
  osascript -e 'quit app id "com.vorssaint.utils.dev"' || true
  sleep 2; pkill -x VorssaintDeveloper || true
  mv /Applications/Mochi.app "$HOME/.Trash/Mochi-vorssaint-$(date +%d%m-%H%M).app"
fi
osascript -e 'quit app id "dev.kevyn.mochi"' 2>/dev/null || true
sleep 0.5
rm -rf /Applications/Mochi.app
cp -R "$APP" /Applications/Mochi.app
open /Applications/Mochi.app
echo "ok: /Applications/Mochi.app"

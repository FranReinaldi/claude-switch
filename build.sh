#!/usr/bin/env bash
# Compila Claude Switch y lo instala en ~/Applications. Uso: ./build.sh
set -eo pipefail
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/claude-switch-build"; APP="$OUT/Claude Switch.app"
rm -rf "$OUT"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -parse-as-library main.swift -o "$APP/Contents/MacOS/ClaudeSwitch"

# Ícono de la app (opcional): si existe ~/.claude-accounts/app-icon.png, se usa ese.
ICON_PNG="$HOME/.claude-accounts/app-icon.png"
ICON_KEY=""
if [ -f "$ICON_PNG" ]; then
  IS="$OUT/icon.iconset"; mkdir "$IS"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$ICON_PNG" --out "$IS/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$ICON_PNG" --out "$IS/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$IS" -o "$APP/Contents/Resources/AppIcon.icns"
  ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string>"
fi

cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Claude Switch</string>
<key>CFBundleIdentifier</key><string>local.claude-switch</string>
<key>CFBundleExecutable</key><string>ClaudeSwitch</string>
$ICON_KEY
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>2.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PL
codesign --force -s - "$APP"
pkill -x ClaudeSwitch || true
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Claude Switch.app"; cp -R "$APP" "$HOME/Applications/"
echo "Instalada en ~/Applications/Claude Switch.app"

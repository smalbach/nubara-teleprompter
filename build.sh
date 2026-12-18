#!/bin/zsh
# Compila y empaqueta Teleprompter.app (necesario para los permisos de micrófono).
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP="Teleprompter.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Teleprompter" "$APP/Contents/MacOS/Teleprompter"
cp Assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Nubara Teleprompter</string>
    <key>CFBundleDisplayName</key><string>Nubara Teleprompter</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>local.teleprompter.app</string>
    <key>CFBundleExecutable</key><string>Teleprompter</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>El teleprompter escucha tu voz para avanzar el texto mientras hablas.</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>Se usa el reconocimiento de voz para saber en qué parte del guion vas.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Listo: $(pwd)/$APP"

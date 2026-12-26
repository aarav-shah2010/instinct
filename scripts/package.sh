#!/bin/zsh
# Builds dist/Instinct.app, and dist/Instinct.dmg with --dmg. Set SIGN_ID to a Developer ID to sign for distribution.
set -e; cd "${0:A:h}/.."
VERSION=${VERSION:-0.1.0}; A=dist/Instinct.app; ID=${SIGN_ID:--}
swift build -c release --product InstinctApp; swift build -c release --product instinct
BIN=$(swift build -c release --show-bin-path)
[[ -d dist ]] && command rm -rf dist/Instinct.app dist/Instinct.dmg dist/icon.iconset
mkdir -p $A/Contents/MacOS $A/Contents/Resources dist/icon.iconset
cp $BIN/InstinctApp $A/Contents/MacOS/Instinct; cp $BIN/instinct $A/Contents/Resources/instinct
mkdir -p $A/Contents/Resources/web/fonts; cp web/{index.html,style.css,icon.svg,app.js,engine.js,mind.js,explain.js,world.js,loom.js,zip.js} $A/Contents/Resources/web/; cp web/fonts/* $A/Contents/Resources/web/fonts/
strip -x $A/Contents/MacOS/Instinct $A/Contents/Resources/instinct 2>/dev/null
$BIN/InstinctApp --icon $PWD/dist/icon.png
for s in 16 32 128 256 512; do sips -z $s $s dist/icon.png --out dist/icon.iconset/icon_${s}x$s.png >/dev/null; sips -z $((s*2)) $((s*2)) dist/icon.png --out dist/icon.iconset/icon_${s}x$s@2x.png >/dev/null; done
iconutil -c icns dist/icon.iconset -o $A/Contents/Resources/icon.icns; command rm -rf dist/icon.iconset
cat > $A/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.instinct.mac</string><key>CFBundleName</key><string>Instinct</string><key>CFBundleExecutable</key><string>Instinct</string><key>CFBundleIconFile</key><string>icon</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>$VERSION</string><key>CFBundleVersion</key><string>$VERSION</string><key>LSMinimumSystemVersion</key><string>14.0</string><key>NSHighResolutionCapable</key><true/>
<key>LSApplicationCategoryType</key><string>public.app-category.productivity</string><key>NSHumanReadableCopyright</key><string>MIT License</string>
<key>NSMicrophoneUsageDescription</key><string>Instinct listens only while you hold a voice request open, and turns it into text on this Mac.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Speech is recognised on this Mac. If that is not possible for your language, Instinct asks you to type.</string>
<key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeName</key><string>Instinct skill</string><key>CFBundleTypeRole</key><string>Viewer</string><key>CFBundleTypeExtensions</key><array><string>instinct</string></array></dict></array>
</dict></plist>
P
codesign --force --sign "$ID" ${SIGN_ID:+--options runtime --timestamp} $A/Contents/Resources/instinct
echo '<?xml version="1.0"?><plist version="1.0"><dict><key>com.apple.security.device.audio-input</key><true/></dict></plist>' > dist/entitlements.plist
codesign --force --sign "$ID" ${SIGN_ID:+--options runtime --timestamp --entitlements dist/entitlements.plist} $A; command rm dist/entitlements.plist; codesign --verify --strict $A
if [[ "$1" == "--dmg" ]]; then mkdir -p dist/dmg; cp -R $A dist/dmg/; ln -sf /Applications dist/dmg/Applications; hdiutil create -quiet -volname Instinct -srcfolder dist/dmg -ov -format UDZO dist/Instinct.dmg; command rm -rf dist/dmg; fi
du -sh $A | cut -f1; [[ "$ID" == "-" ]] && echo "Signed for this Mac only. Other Macs will warn until it is signed with a Developer ID and notarised."; true

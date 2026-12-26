#!/bin/zsh
# Tests app steps and window control for real, on the small app in Tests/InstinctTestApp and on nothing else.
# Needs Accessibility for the terminal it runs in.
set -e; cd "${0:A:h}/.."
swift build --product InstinctTestApp; swift build --product instinct; B=$(swift build --show-bin-path); A=$B/InstinctTestApp.app
mkdir -p $A/Contents/MacOS; cp $B/InstinctTestApp $A/Contents/MacOS/
echo '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>app.instinct.testapp</string><key>CFBundleExecutable</key><string>InstinctTestApp</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleName</key><string>InstinctTestApp</string></dict></plist>' > $A/Contents/Info.plist
codesign --force --sign - $A 2>/dev/null
$B/instinct check-access $A

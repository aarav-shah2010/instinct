#!/bin/sh
# Runs the test suite. Works with the Command Line Tools alone; full Xcode is not required.
cd "$(dirname "$0")/.." || exit 1
D=$(xcode-select -p)
F="$D/Library/Developer/Frameworks"
if [ -d "$F/Testing.framework" ]; then
  set -- -Xswiftc "-F$F" -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays -Xlinker "-F$F" -Xlinker -rpath -Xlinker "$F" -Xlinker -rpath -Xlinker "$D/Library/Developer/usr/lib" "$@"
fi
exec swift test --parallel "$@"

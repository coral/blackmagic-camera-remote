#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
app=".build/BM Remote.app"
mkdir -p "$app/Contents/MacOS"
install -m 644 Packaging/Info.plist "$app/Contents/Info.plist"
install -m 755 .build/release/BMRemote "$app/Contents/MacOS/BMRemote"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [[ ${1:-} == --build-only ]]; then exit 0; fi
dest="${HOME}/Applications/BM Remote.app"
mkdir -p "$HOME/Applications"
ditto "$app" "$dest"
echo "$dest"
if [[ ${1:-} == --launch ]]; then open "$dest"; fi

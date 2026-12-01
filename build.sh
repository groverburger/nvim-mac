#!/bin/zsh
# Builds Neovim.app into ./build. Pass --install to copy it to /Applications and make it
# the default editor for .txt, .md and .lua files.
set -euo pipefail
cd "${0:A:h}"

swift build -c release
APP=build/Neovim.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/NvimApp" "$APP/Contents/MacOS/Neovim"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/Neovim.app
  cp -R "$APP" /Applications/
  LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  "$LSREGISTER" -u "$PWD/$APP" 2>/dev/null || true   # so Finder opens files with the installed copy
  "$LSREGISTER" -f /Applications/Neovim.app
  echo "Installed to /Applications/Neovim.app"
  swift scripts/make-default.swift
fi

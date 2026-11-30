#!/bin/zsh
# Builds Neovim.app into ./build. Pass --install to copy it to /Applications.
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
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Neovim.app
  echo "Installed to /Applications/Neovim.app"
fi

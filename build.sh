#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [ "$(uname)" != Darwin ] || [ "$(uname -m)" != arm64 ]; then
  echo "Сборка требует macOS на Apple Silicon."; exit 1
fi
swift build -c release
BIN="$(swift build -c release --show-bin-path)/GigaDictaphone"
APP="dist/GigaDictaphone.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/GigaDictaphone"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/worker.py Resources/Setup.command "$APP/Contents/Resources/"
chmod +x "$APP/Contents/Resources/Setup.command"
if command -v uv >/dev/null; then
  cp "$(command -v uv)" "$APP/Contents/Resources/uv"
  chmod +x "$APP/Contents/Resources/uv"
  codesign --force --sign - "$APP/Contents/Resources/uv"
fi
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
if [ "${1:-}" = "--dmg" ]; then
  rm -f dist/GigaDictaphone-M1.dmg
  STAGE="$(mktemp -d)"
  trap 'rm -rf "$STAGE"' EXIT
  ditto "$APP" "$STAGE/GigaDictaphone.app"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -volname "Giga Dictaphone" -srcfolder "$STAGE" -format UDZO dist/GigaDictaphone-M1.dmg
fi
echo "Готово: $APP"

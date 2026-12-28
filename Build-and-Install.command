#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if ! xcode-select -p >/dev/null 2>&1; then
  xcode-select --install
  printf '\nУстановите инструменты Xcode, затем повторно откройте этот файл.\n'
  exit 1
fi
bash build.sh --dmg
open dist/GigaDictaphone-M1.dmg

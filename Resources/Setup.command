#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$HOME/Library/Application Support/GigaDictaphone"
mkdir -p "$ROOT"
rm -f "$ROOT/model-ready.txt"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
echo "=== Giga Диктофон: первичная установка ==="
echo "Потребуется интернет и несколько ГБ свободного места."
if [ "$(uname -m)" != arm64 ]; then
  echo "Эта сборка рассчитана на Apple Silicon."; exit 1
fi
P="$ROOT/venv/bin/python"
PKG='gigaam[torch] @ https://github.com/salute-developers/GigaAM/archive/323ca6982c2238f9a7dd728e769dce09e1bcb908.zip'
UV="$PWD/uv"
if [ -x "$UV" ]; then
  if [ ! -x "$P" ]; then
    "$UV" venv --python 3.12 "$ROOT/venv"
  fi
  "$UV" pip install --python "$P" "$PKG" onnxscript
else
PY=""
for p in /opt/homebrew/bin/python3.12 /opt/homebrew/bin/python3.11 /usr/local/bin/python3.12 /usr/local/bin/python3.11; do
  if [ -x "$p" ]; then PY="$p"; break; fi
done
if [ -z "$PY" ]; then
  if ! command -v brew >/dev/null; then
    echo "Установите Homebrew с https://brew.sh и повторите настройку."
    echo "Или установите Python 3.12 с python.org."
    exit 1
  fi
  brew install python@3.12
  PY=/opt/homebrew/bin/python3.12
fi
"$PY" -m venv "$ROOT/venv"
P="$ROOT/venv/bin/python"
"$P" -m pip install --upgrade pip wheel
"$P" -m pip install "$PKG" onnxscript
fi
"$P" -u worker.py --prepare
echo "Готово. Вернитесь в приложение и нажмите кнопку записи."

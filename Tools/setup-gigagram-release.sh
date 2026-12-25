#!/usr/bin/env bash
# One-time configuration of GigaGram's independent release credentials.
# Run locally; this script never uploads a signing key outside GitHub Actions secrets.
set -euo pipefail
umask 077
repo=nachichkokostyaa-dev/GigaGram
package=dev.nachichkokostyaa.gigagram.web
if [ "$#" -ne 1 ]; then
  echo "Usage: bash Tools/setup-gigagram-release.sh /path/to/google-services.json"
  exit 2
fi
firebase="$1"
for cmd in gh keytool openssl python3; do
  command -v "$cmd" >/dev/null || { echo "Install $cmd first."; exit 1; }
done
python3 - "$firebase" "$package" <<'PY'
import json, sys
try:
    with open(sys.argv[1]) as f:
        d=json.load(f)
    assert any(c['client_info']['android_client_info']['package_name']==sys.argv[2] for c in d['client'])
except (OSError, ValueError, KeyError, AssertionError, TypeError):
    raise SystemExit('Firebase file must contain the GigaGram Android package: '+sys.argv[2])
PY
if ! gh auth status --hostname github.com >/dev/null 2>&1; then
  gh auth login --hostname github.com --web
fi
read -r -p "GigaGram Telegram API ID (your own app): " api_id
read -r -s -p "GigaGram Telegram API hash: " api_hash
echo
[[ "$api_id" =~ ^[0-9]+$ && "$api_id" != 0 && "$api_hash" =~ ^[0-9a-fA-F]{32}$ ]] || { echo 'Invalid API details'; exit 1; }
names=$(gh secret list --repo "$repo" --app actions | awk '{print $1}')
dir="$HOME/.config/gigagram/signing"
key="$dir/gigagram.p12"
pass="$dir/password"
has_key=false
has_pass=false
if grep -qx GIGAGRAM_KEYSTORE_B64 <<<"$names"; then has_key=true; fi
if grep -qx GIGAGRAM_KEYSTORE_PASSWORD <<<"$names"; then has_pass=true; fi
if [ "$has_key" = true ] && [ "$has_pass" = true ]; then
  echo "Existing repository signing credentials will be kept unchanged."
elif [ "$has_key" != "$has_pass" ]; then
  echo "Only one signing secret exists. Stop: restore the original pair before continuing."
  exit 1
else
  mkdir -p "$dir"
  chmod 700 "$dir"
  if [ -e "$key" ] || [ -e "$pass" ]; then
    [ -s "$key" ] && [ -s "$pass" ] || { echo "Signing backup incomplete; restore it first."; exit 1; }
  else
    openssl rand -hex 32 > "$pass"
    keytool -genkeypair -storetype PKCS12 -keystore "$key" -storepass:file "$pass" -keypass:file "$pass" -alias gigagram -keyalg RSA -keysize 3072 -validity 10000 -dname "CN=GigaGram Release,O=GigaGram"
  fi
  keytool -list -keystore "$key" -storetype PKCS12 -storepass:file "$pass" -alias gigagram >/dev/null
  base64 < "$key" | tr -d '\r\n' | gh secret set GIGAGRAM_KEYSTORE_B64 --repo "$repo" --app actions
  tr -d '\r\n' < "$pass" | gh secret set GIGAGRAM_KEYSTORE_PASSWORD --repo "$repo" --app actions
  echo "Keep a secure backup of $dir; it is required to recover the signing key."
fi
printf '%s' "$api_id" | gh secret set GIGAGRAM_API_ID --repo "$repo" --app actions
printf '%s' "$api_hash" | gh secret set GIGAGRAM_API_HASH --repo "$repo" --app actions
gh secret set GIGAGRAM_GOOGLE_SERVICES_JSON --repo "$repo" --app actions < "$firebase"
unset api_id api_hash
echo "Release configuration saved. Start a new signed-release run (or push an update to gigagram-dev)."

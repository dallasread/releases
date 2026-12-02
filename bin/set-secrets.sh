#!/bin/sh
# Sets the release secrets on the apps' repos. Each input is optional; its secrets are set only when it is given.
#   DEVELOPER_ID_P12  the G2 "Developer ID Application" .p12 (Keychain Access, File > Export Items, with a password)
#   API_KEY_P8        the App Store Connect AuthKey_<key id>.p8
#   API_ISSUER        its issuer ID
#   DISTRIBUTION_P12  the "Apple Distribution" .p12
# The .p12 passwords are asked for. Name repos to set only those; the default is every repo.
#   DEVELOPER_ID_P12=~/Desktop/developer-id.p12 bin/set-secrets.sh dallasread/biz
set -e
here=$(cd "$(dirname "$0")" && pwd)
fail() { echo "set-secrets: $*" >&2; exit 1; }
updater=$HOME/.config/66scripts/updater.key
# <repo> <gh account> [updater]
repos='followalong/www.followalong.com followalong
dallasread/app.66scripts.com dallasread updater
Dev-Review-Inc/dev.review dallasread
dallasread/biz dallasread
dallasread/app.togetherprogress.com dallasread'

[ -n "$DEVELOPER_ID_P12$API_KEY_P8$DISTRIBUTION_P12" ] || fail "set DEVELOPER_ID_P12, API_KEY_P8 or DISTRIBUTION_P12"
for repo in "$@"; do
  echo "$repos" | cut -d' ' -f1 | grep -qxF "$repo" || fail "not one of the repos: $repo"
done
ask() { # <prompt>
  printf '%s: ' "$1" >&2
  if [ -t 0 ]; then stty -echo; read -r answer; stty echo; echo >&2; else read -r answer; fi
  echo "$answer"
}

if [ -n "$DEVELOPER_ID_P12" ]; then
  devid_pw=$(ask "Password of $DEVELOPER_ID_P12")
  identity=$(APPLE_CERTIFICATE=$(base64 -i "$DEVELOPER_ID_P12") APPLE_CERTIFICATE_PASSWORD=$devid_pw \
    APPLE_SIGNING_IDENTITY="Developer ID Application" "$here/signing-check.sh")
  identity=${identity#identity=}
fi
if [ -n "$API_KEY_P8" ]; then
  [ -n "$API_ISSUER" ] || fail "API_KEY_P8 needs API_ISSUER"
  key_id=$(basename "$API_KEY_P8" .p8 | sed -n 's/^AuthKey_//p')
  [ -n "$key_id" ] || fail "API_KEY_P8 is not named AuthKey_<key id>.p8"
fi
if [ -n "$DISTRIBUTION_P12" ]; then
  dist_pw=$(ask "Password of $DISTRIBUTION_P12")
  subject() { DIST_PW=$dist_pw openssl pkcs12 -in "$DISTRIBUTION_P12" -passin env:DIST_PW -nokeys -clcerts "$@" 2>/dev/null | openssl x509 -noout -subject; }
  dist=$(subject || subject -legacy) || fail "cannot open $DISTRIBUTION_P12 with that password"
  echo "$dist" | grep -Eq "(Apple|iPhone) Distribution" || fail "not a distribution certificate: $dist"
fi

echo "$repos" | while read -r repo account flag; do
  [ $# -eq 0 ] || printf '%s\n' "$@" | grep -qxF "$repo" || continue
  GH_TOKEN=$(gh auth token --user "$account"); export GH_TOKEN
  if [ -n "$identity" ]; then
    base64 -i "$DEVELOPER_ID_P12" | gh secret set APPLE_CERTIFICATE -R "$repo"
    printf '%s' "$devid_pw" | gh secret set APPLE_CERTIFICATE_PASSWORD -R "$repo"
    gh secret set APPLE_SIGNING_IDENTITY -R "$repo" -b "$identity"
    [ "$flag" != updater ] || gh secret set TAURI_SIGNING_PRIVATE_KEY -R "$repo" < "$updater"
  fi
  if [ -n "$key_id" ]; then
    gh secret set APPLE_API_KEY -R "$repo" -b "$key_id"
    gh secret set APPLE_API_ISSUER -R "$repo" -b "$API_ISSUER"
    base64 -i "$API_KEY_P8" | gh secret set APPLE_API_KEY_P8 -R "$repo"
  fi
  if [ -n "$dist" ]; then
    base64 -i "$DISTRIBUTION_P12" | gh secret set APPLE_DISTRIBUTION_P12 -R "$repo"
    printf '%s' "$dist_pw" | gh secret set APPLE_DISTRIBUTION_P12_PASSWORD -R "$repo"
  fi
  echo "set-secrets: set on $repo" >&2
done
echo "set-secrets: done. Delete the .p12 files now." >&2

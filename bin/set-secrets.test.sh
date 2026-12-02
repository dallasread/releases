#!/bin/sh
# set-secrets.sh with throwaway certificates and a gh that logs instead of setting.
set -e
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "set-secrets.test: $*" >&2; exit 1; }
name="Developer ID Application: Test Person (TEAM123456)"

openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=Developer ID Certification Authority/OU=G2/O=Apple Inc./C=US" \
  -keyout "$tmp/ca.key" -out "$tmp/ca.pem" 2>/dev/null
leaf() { # <file> <common name>
  openssl req -newkey rsa:2048 -nodes -subj "/CN=$2/OU=TEAM123456" -keyout "$tmp/$1.key" -out "$tmp/$1.csr" 2>/dev/null
  openssl x509 -req -in "$tmp/$1.csr" -CA "$tmp/ca.pem" -CAkey "$tmp/ca.key" -set_serial "0x$(openssl rand -hex 8)" -days 1 -out "$tmp/$1.pem" 2>/dev/null
  openssl pkcs12 -export -inkey "$tmp/$1.key" -in "$tmp/$1.pem" -certfile "$tmp/ca.pem" -passout "pass:$1-pw" -out "$tmp/$1.p12"
}
leaf devid "$name"
leaf dist "Apple Distribution: Test Person (TEAM123456)"
echo "private key" > "$tmp/AuthKey_KEY123.p8"
mkdir -p "$tmp/home/.config/66scripts" "$tmp/bin"
echo "updater key" > "$tmp/home/.config/66scripts/updater.key"

# gh secret set <NAME> -R <repo> [-b <value>] logs "<repo> <NAME> <value>"; without -b the value is stdin.
cat > "$tmp/bin/gh" <<'EOF'
#!/bin/sh
[ "$1" = auth ] && { echo token; exit; }
name=$3 repo=$5
if [ "$6" = -b ]; then value=$7; else value=$(cat); fi
echo "$repo $name $value" >> "$GH_LOG"
EOF
chmod +x "$tmp/bin/gh"

run() { # <passwords> [repo...], with the inputs in the environment
  pw=$1; shift
  : > "$tmp/log"
  printf '%b' "$pw" | HOME="$tmp/home" PATH="$tmp/bin:$PATH" GH_LOG="$tmp/log" "$here/set-secrets.sh" "$@"
}
has() { grep -qxF "$1" "$tmp/log" || fail "not set: $1"; }
count() { [ "$(wc -l < "$tmp/log" | tr -d ' ')" = "$1" ] || { cat "$tmp/log" >&2; fail "set $(wc -l < "$tmp/log") secrets, not $1"; }; }

# Every input, one repo.
# Each case runs in a subshell: sh keeps the assignments before a function call.
(DEVELOPER_ID_P12=$tmp/devid.p12 API_KEY_P8=$tmp/AuthKey_KEY123.p8 API_ISSUER=issuer-uuid DISTRIBUTION_P12=$tmp/dist.p12 \
  run 'devid-pw\ndist-pw\n' dallasread/biz >/dev/null 2>&1) || fail "every input for dallasread/biz"
count 8
has "dallasread/biz APPLE_CERTIFICATE $(base64 -i "$tmp/devid.p12")"
has "dallasread/biz APPLE_CERTIFICATE_PASSWORD devid-pw"
has "dallasread/biz APPLE_SIGNING_IDENTITY $name"
has "dallasread/biz APPLE_API_KEY KEY123"
has "dallasread/biz APPLE_API_ISSUER issuer-uuid"
has "dallasread/biz APPLE_API_KEY_P8 $(base64 -i "$tmp/AuthKey_KEY123.p8")"
has "dallasread/biz APPLE_DISTRIBUTION_P12 $(base64 -i "$tmp/dist.p12")"
has "dallasread/biz APPLE_DISTRIBUTION_P12_PASSWORD dist-pw"

# Only the Developer ID, every repo; the updater key goes to 66 Scripts alone.
(DEVELOPER_ID_P12=$tmp/devid.p12 run 'devid-pw\n' >/dev/null 2>&1) || fail "the Developer ID on every repo"
count 16
for repo in followalong/www.followalong.com dallasread/app.66scripts.com Dev-Review-Inc/dev.review dallasread/biz dallasread/app.togetherprogress.com; do
  has "$repo APPLE_SIGNING_IDENTITY $name"
done
has "dallasread/app.66scripts.com TAURI_SIGNING_PRIVATE_KEY updater key"

# Nothing is set when an input is wrong.
if (DEVELOPER_ID_P12=$tmp/devid.p12 run 'wrong\n' >/dev/null 2>&1); then fail "a wrong Developer ID password"; fi
count 0
if (DISTRIBUTION_P12=$tmp/dist.p12 run 'wrong\n' >/dev/null 2>&1); then fail "a wrong distribution password"; fi
count 0
if (DISTRIBUTION_P12=$tmp/devid.p12 run 'devid-pw\n' >/dev/null 2>&1); then fail "a Developer ID as the distribution .p12"; fi
count 0
if (API_KEY_P8=$tmp/AuthKey_KEY123.p8 run '' >/dev/null 2>&1); then fail "an API key without API_ISSUER"; fi
count 0
if (DEVELOPER_ID_P12=$tmp/devid.p12 run 'devid-pw\n' someone/else >/dev/null 2>&1); then fail "an unknown repo"; fi
count 0
if (run '' >/dev/null 2>&1); then fail "no inputs"; fi
count 0
echo "set-secrets.test: ok"

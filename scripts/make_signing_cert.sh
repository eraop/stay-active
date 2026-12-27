#!/bin/bash
# Creates the self-signed certificate that signs StayActive.
# Signing every build with the same certificate keeps the app's code requirement
# stable, so macOS keeps the Accessibility permission after updates.
#   scripts/make_signing_cert.sh [output-dir]     default: ~/.stay-active-signing
# Writes signing.p12 and signing.password. Keep both private and back them up:
# a new certificate makes every user grant Accessibility again once.
set -euo pipefail

NAME="StayActive Self-Signed"
OUT="${1:-$HOME/.stay-active-signing}"
# LibreSSL writes a PKCS#12 file that `security import` can read.
OPENSSL=/usr/bin/openssl

if [[ -e "$OUT/signing.p12" ]]; then
  echo "$OUT/signing.p12 already exists; refusing to replace it." >&2
  exit 1
fi
mkdir -p "$OUT"
chmod 700 "$OUT"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$TMP/cert.cnf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2> /dev/null
PASSWORD="$("$OPENSSL" rand -hex 24)"
"$OPENSSL" pkcs12 -export -name "$NAME" -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -passout "pass:$PASSWORD" -out "$OUT/signing.p12"
printf '%s' "$PASSWORD" > "$OUT/signing.password"
chmod 600 "$OUT/signing.p12" "$OUT/signing.password"

echo "Wrote $OUT/signing.p12 and $OUT/signing.password (identity \"$NAME\")"

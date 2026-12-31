#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="${SOTTO_SIGN_IDENTITY:-Sotto Local Dev}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

if security find-identity -v -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "\"$CERT_NAME\""; then
  echo "Code signing identity '$CERT_NAME' already exists."
  exit 0
fi

cat <<EOF > "$TMP_DIR/cert.cnf"
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no

[dn]
CN = $CERT_NAME

[ext]
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
basicConstraints = critical,CA:false
subjectKeyIdentifier = hash
EOF

echo "Generating self-signed code signing certificate '$CERT_NAME'..."
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$TMP_DIR/key.pem" \
  -out "$TMP_DIR/cert.pem" \
  -days 3650 \
  -config "$TMP_DIR/cert.cnf" 2>/dev/null

openssl pkcs12 -export \
  -inkey "$TMP_DIR/key.pem" \
  -in "$TMP_DIR/cert.pem" \
  -out "$TMP_DIR/cert.p12" \
  -passout pass:sotto-local \
  -name "$CERT_NAME"

security import "$TMP_DIR/cert.p12" \
  -k "$KEYCHAIN" \
  -P sotto-local \
  -T /usr/bin/codesign \
  -T /usr/bin/security

echo "Imported '$CERT_NAME' into login keychain."
echo "Note: For macOS TCC to treat it as trusted, open Keychain Access, double-click '$CERT_NAME', expand Trust, and set 'Code Signing' to 'Always Trust'."

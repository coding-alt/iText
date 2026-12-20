#!/bin/bash
# Creates a dedicated self-signed code signing identity in the login keychain.
#
# macOS TCC (Screen Recording, Accessibility, ...) binds permissions to the
# app's designated requirement. Ad-hoc signatures use the binary's cdhash, so
# every rebuild looks like a new app. Signing with a stable identity keeps the
# designated requirement stable across rebuilds and updates.
set -euo pipefail

IDENTITY="${CODESIGN_IDENTITY:-iText Local Signing}"
KEYCHAIN="${KEYCHAIN_PATH:-$HOME/Library/Keychains/login.keychain-db}"

if security find-identity -p codesigning 2>/dev/null | grep -Fq "\"$IDENTITY\""; then
    echo "Code signing identity already exists: $IDENTITY"
    exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
PASS="$(openssl rand -hex 24)"

openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -days 3650 \
    -subj "/CN=$IDENTITY/O=iText/C=CN" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=critical,codeSigning" \
    -addext "basicConstraints=critical,CA:FALSE" >/dev/null 2>&1

if ! openssl pkcs12 -export -legacy \
    -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
    -out "$WORK/id.p12" -passout "pass:$PASS" >/dev/null 2>&1; then
    openssl pkcs12 -export \
        -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
        -out "$WORK/id.p12" -passout "pass:$PASS" \
        -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1 >/dev/null 2>&1
fi

security import "$WORK/id.p12" -k "$KEYCHAIN" -P "$PASS" \
    -T /usr/bin/codesign -T /usr/bin/security -A >/dev/null

if ! security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -Fq "\"$IDENTITY\""; then
    echo "error: failed to import code signing identity: $IDENTITY" >&2
    exit 1
fi

echo "Created code signing identity: $IDENTITY"
security find-certificate -c "$IDENTITY" "$KEYCHAIN" 2>/dev/null | openssl x509 -noout -fingerprint -sha1 2>/dev/null || true

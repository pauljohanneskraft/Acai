#!/usr/bin/env bash
# Imports the shared Apple Development certificate into an unlocked keychain. Without a usable one,
# automatic signing creates a new certificate in the developer account on every release job.
#
#   DEVELOPMENT_CERTIFICATE_BASE64=… DEVELOPMENT_CERTIFICATE_PASSWORD=… \
#       Scripts/ci_import_development_certificate.sh <keychain-path>
set -euo pipefail

KEYCHAIN_PATH="$1"

fail() {
    echo "::error title=Apple Development certificate::$1"
    exit 1
}

[ -n "${DEVELOPMENT_CERTIFICATE_BASE64:-}" ] || fail "The DEVELOPMENT_CERTIFICATE_BASE64 secret is not set."
[ -n "${DEVELOPMENT_CERTIFICATE_PASSWORD:-}" ] || fail "The DEVELOPMENT_CERTIFICATE_PASSWORD secret is not set."

WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT
P12="$WORK_DIR/development.p12"
PEM="$WORK_DIR/development.pem"

printf '%s' "$DEVELOPMENT_CERTIFICATE_BASE64" | base64 --decode > "$P12" \
    || fail "DEVELOPMENT_CERTIFICATE_BASE64 is not valid base64."
# The system LibreSSL reads Keychain Access's legacy PKCS#12 encryption; Homebrew's OpenSSL 3 does not.
/usr/bin/openssl pkcs12 -in "$P12" -passin env:DEVELOPMENT_CERTIFICATE_PASSWORD -nokeys -clcerts -out "$PEM" \
    || fail "The certificate can't be opened; check DEVELOPMENT_CERTIFICATE_PASSWORD and the exported .p12."

SUBJECT=$(/usr/bin/openssl x509 -in "$PEM" -noout -subject) || fail "The .p12 contains no certificate."
[[ "$SUBJECT" == *"Apple Development:"* ]] || fail "The .p12 does not hold an Apple Development certificate."

EXPORT_OPTIONS="$(dirname "$0")/../App/ci/ExportOptions-iOS.plist"
TEAM_ID=$(/usr/libexec/PlistBuddy -c "Print :teamID" "$EXPORT_OPTIONS") || fail "No teamID in $EXPORT_OPTIONS."
[[ "$SUBJECT/" == *"/OU=$TEAM_ID/"* ]] || fail "The certificate does not belong to team $TEAM_ID."

EXPIRY=$(/usr/bin/openssl x509 -in "$PEM" -noout -enddate | cut -d= -f2)
/usr/bin/openssl x509 -in "$PEM" -noout -checkend 0 > /dev/null \
    || fail "The certificate expired on $EXPIRY; create a new one and update both DEVELOPMENT_CERTIFICATE secrets."
/usr/bin/openssl x509 -in "$PEM" -noout -checkend 2592000 > /dev/null \
    || echo "::warning title=Apple Development certificate::The certificate expires on $EXPIRY."

security import "$P12" -P "$DEVELOPMENT_CERTIFICATE_PASSWORD" -A -t cert -f pkcs12 -k "$KEYCHAIN_PATH"

FINGERPRINT=$(/usr/bin/openssl x509 -in "$PEM" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d ':')
IDENTITIES=$(security find-identity -p codesigning "$KEYCHAIN_PATH")
[[ "$IDENTITIES" == *"$FINGERPRINT"* ]] \
    || fail "The certificate was imported without its private key; export it from My Certificates as a .p12."

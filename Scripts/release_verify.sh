#!/usr/bin/env bash
# Unpacks a release archive and runs both binaries, on a machine that may have no Swift installed.
#
# Usage: Scripts/release_verify.sh <archive.tar.gz> [expected-version]
set -euo pipefail

cd "$(dirname "$1")"
ARCHIVE=$(basename "$1")
EXPECTED="${2:-}"

if command -v sha256sum > /dev/null; then
    sha256sum -c "$ARCHIVE.sha256"
else
    shasum -a 256 -c "$ARCHIVE.sha256"
fi

DIR=$(mktemp -d)
trap 'rm -rf "$DIR"' EXIT
tar -xzf "$ARCHIVE" -C "$DIR"

VERSION=$("$DIR/acai" --version)
"$DIR/acai-mcp" < /dev/null
if [ -n "$EXPECTED" ] && [ "$VERSION" != "$EXPECTED" ]; then
    echo "✗ acai --version is $VERSION, but the release is $EXPECTED" >&2
    exit 1
fi
echo "✓ $ARCHIVE runs, version $VERSION"

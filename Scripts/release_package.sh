#!/usr/bin/env bash
# Builds acai and acai-mcp for one release asset and packs them as acai-<platform>-<arch>.tar.gz.
#
# Usage: Scripts/release_package.sh (macos|linux) (arm64|x86_64)
set -euo pipefail

PLATFORM="$1"
ARCH="$2"
ASSET="acai-$PLATFORM-$ARCH.tar.gz"
cd "$(dirname "$0")/.."

case "$PLATFORM" in
    macos) BUILD=(swift build -c release --arch "$ARCH"); STRIP=(strip -x) ;;
    # The target machine has no Swift runtime.
    linux) BUILD=(swift build -c release --static-swift-stdlib); STRIP=(strip) ;;
    *) echo "✗ Unknown platform: $PLATFORM" >&2; exit 1 ;;
esac

architecture() {
    if [ "$PLATFORM" = macos ]; then
        lipo -archs "$1"
    else
        readelf -h "$1" | sed -n 's/.*Machine: *//p' | sed 's/.*X86-64/x86_64/; s/AArch64/arm64/'
    fi
}

"${BUILD[@]}" --product AcaiCLI
"${BUILD[@]}" --product AcaiMCP
BIN_PATH=$("${BUILD[@]}" --show-bin-path)

DIST=$(mktemp -d)
trap 'rm -rf "$DIST"' EXIT
cp "$BIN_PATH/AcaiCLI" "$DIST/acai"
cp "$BIN_PATH/AcaiMCP" "$DIST/acai-mcp"
"${STRIP[@]}" "$DIST/acai" "$DIST/acai-mcp"

for BINARY in acai acai-mcp; do
    ACTUAL=$(architecture "$DIST/$BINARY")
    [ "$ACTUAL" = "$ARCH" ] || { echo "✗ $BINARY is built for '$ACTUAL', not $ARCH" >&2; exit 1; }
done

tar -C "$DIST" -czf "$ASSET" acai acai-mcp
if command -v sha256sum > /dev/null; then sha256sum "$ASSET"; else shasum -a 256 "$ASSET"; fi > "$ASSET.sha256"
echo "✓ $ASSET ($ARCH)"

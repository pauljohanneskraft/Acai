#!/usr/bin/env bash

# Installs the CLI binary built by cli_create.sh into a system path.
#
# Usage:
#   ./Scripts/cli_install.sh [install-dir]
#
# If no install-dir is provided, the script defaults to /usr/local/bin
# (or /opt/homebrew/bin if that exists). It will prompt for sudo if needed.

set -euo pipefail

readonly CLI_NAME="acai"
readonly SOURCE_BIN=".build/artifacts/$CLI_NAME"

# Determine destination directory
INSTALL_DIR="${1:-}"
if [[ -z "$INSTALL_DIR" ]]; then
  if [[ -d "/usr/local/bin" ]]; then
    INSTALL_DIR="/usr/local/bin"
  elif [[ -d "/opt/homebrew/bin" ]]; then
    INSTALL_DIR="/opt/homebrew/bin"
  else
    INSTALL_DIR="/usr/local/bin"
  fi
fi

echo "🔧 Installing CLI '$CLI_NAME' to $INSTALL_DIR ..."

# Ensure source exists
if [[ ! -f "$SOURCE_BIN" ]]; then
  echo "❌ Source binary not found at $SOURCE_BIN"
  echo "   Build it first with: ./Scripts/cli_create.sh"
  exit 1
fi

# Ensure destination directory exists
if [[ ! -d "$INSTALL_DIR" ]]; then
  echo "📁 Creating directory $INSTALL_DIR ..."
  if mkdir -p "$INSTALL_DIR" 2>/dev/null; then
    :
  else
    sudo mkdir -p "$INSTALL_DIR" || { echo "❌ Failed to create $INSTALL_DIR"; exit 1; }
  fi
fi

DEST="$INSTALL_DIR/$CLI_NAME"

# Copy the binary
if cp "$SOURCE_BIN" "$DEST" 2>/dev/null; then
  :
else
  sudo cp "$SOURCE_BIN" "$DEST" || { echo "❌ Failed to copy to $DEST"; exit 1; }
fi

# Ensure executable bit
if chmod +x "$DEST" 2>/dev/null; then
  :
else
  sudo chmod +x "$DEST" || { echo "❌ Failed to set executable bit on $DEST"; exit 1; }
fi

# Optionally strip symbols to reduce size
if command -v strip >/dev/null 2>&1; then
  strip -x "$DEST" 2>/dev/null || true
fi

# PATH hint
case ":$PATH:" in
  *":$INSTALL_DIR:"*) IN_PATH=1 ;;
  *) IN_PATH=0 ;;
esac

echo "✅ Installed: $DEST"
if [[ $IN_PATH -eq 0 ]]; then
  echo "⚠️  Note: $INSTALL_DIR is not in your PATH. Add it to your shell profile to run '$CLI_NAME' directly."
fi

# Quick verification hint
if command -v "$CLI_NAME" >/dev/null 2>&1; then
  echo "▶️  Try: $CLI_NAME --help"
fi

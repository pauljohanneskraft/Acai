#!/usr/bin/env bash

# Uninstalls the macOS app bundle installed by app_install.sh
#
# Usage:
#   ./Scripts/app_uninstall.sh [install-dir]
#
# If no install-dir is provided, defaults to /Applications.

set -euo pipefail

readonly APP_NAME="Acai.app"

DEST_DIR="${1:-/Applications}"

DEST_APP="$DEST_DIR/$APP_NAME"

if [[ ! -d "$DEST_APP" ]]; then
  echo "ℹ️  $DEST_APP not found. Nothing to uninstall."
  exit 0
fi

echo "🧹 Uninstalling app at $DEST_APP ..."
if rm -rf "$DEST_APP" 2>/dev/null; then
  :
else
  sudo rm -rf "$DEST_APP" || { echo "❌ Failed to remove $DEST_APP"; exit 1; }
fi

echo "✅ Uninstalled $APP_NAME"

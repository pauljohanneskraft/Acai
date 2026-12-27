#!/usr/bin/env bash

# Installs the macOS app bundle built by app_create.sh into Applications.
#
# Usage:
#   ./Scripts/app_install.sh [destination-dir]
#
# If no destination is provided, defaults to /Applications.
# It will prompt for sudo if necessary.

set -euo pipefail

readonly APP_NAME="Acai.app"
readonly SOURCE_APP_DIR=".build/artifacts/$APP_NAME"

DEST_DIR="${1:-/Applications}"

echo "📦 Installing app '$APP_NAME' to $DEST_DIR ..."

# Ensure source exists
if [[ ! -d "$SOURCE_APP_DIR" ]]; then
  echo "❌ App bundle not found at $SOURCE_APP_DIR"
  echo "   Build it first with: ./Scripts/app_create.sh"
  exit 1
fi

# Ensure destination directory exists
if [[ ! -d "$DEST_DIR" ]]; then
  echo "📁 Creating directory $DEST_DIR ..."
  if mkdir -p "$DEST_DIR" 2>/dev/null; then
    :
  else
    sudo mkdir -p "$DEST_DIR" || { echo "❌ Failed to create $DEST_DIR"; exit 1; }
  fi
fi

DEST_APP="$DEST_DIR/$APP_NAME"

# If an app already exists, remove it first
if [[ -d "$DEST_APP" ]]; then
  echo "♻️  Replacing existing $DEST_APP ..."
  if rm -rf "$DEST_APP" 2>/dev/null; then
    :
  else
    sudo rm -rf "$DEST_APP" || { echo "❌ Failed to remove existing $DEST_APP"; exit 1; }
  fi
fi

# Copy the app bundle
if cp -R "$SOURCE_APP_DIR" "$DEST_APP" 2>/dev/null; then
  :
else
  sudo cp -R "$SOURCE_APP_DIR" "$DEST_APP" || { echo "❌ Failed to copy app to $DEST_APP"; exit 1; }
fi

echo "✅ Installed: $DEST_APP"

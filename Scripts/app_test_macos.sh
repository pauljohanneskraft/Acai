#!/usr/bin/env bash
# Regenerates the Xcode project and builds the macOS UI test target (the snapshot tests).
# Defaults to build-for-testing only: unlike iOS, there's no simulator for macOS, so an actual
# `xcodebuild test` run drives real windows/mouse/keyboard on this Mac. Pass --run to opt in.
#
# Full xcodebuild output goes to LOG_PATH; stdout stays to a concise summary.
#
# Usage: Scripts/app_test_macos.sh [--run]
set -euo pipefail

ACTION="build-for-testing"
[ "${1:-}" = "--run" ] && ACTION="test"
LOG_PATH="$(mktemp "${TMPDIR:-/tmp}/acai-app-test-macos.XXXXXX")"

cd "$(dirname "$0")/../App"

echo "▸ xcodegen generate"
if ! xcodegen generate --spec project.yml > "$LOG_PATH" 2>&1; then
    echo "✗ xcodegen generate failed:"; tail -40 "$LOG_PATH"; exit 1
fi

echo "▸ xcodebuild $ACTION -scheme Acai-macOSUITests -destination platform=macOS (log: $LOG_PATH)"
STATUS=0
# A real macOS binary needs at least an ad-hoc signature to launch at all on Apple Silicon —
# CODE_SIGNING_ALLOWED=NO makes AMFI kill it on launch with "Acai.app is damaged and can't be
# opened". Ad-hoc signing needs no certificate/team.
xcodebuild "$ACTION" \
    -project Acai.xcodeproj \
    -scheme Acai-macOSUITests \
    -destination "platform=macOS" \
    CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=YES DEVELOPMENT_TEAM="" \
    > "$LOG_PATH" 2>&1 || STATUS=$?

echo "── Result summary ──"
grep -E "Test Suite '.*' (passed|failed)|error:|Executed .* tests?, with .* failures?|BUILD SUCCEEDED|BUILD FAILED" "$LOG_PATH" | tail -60 || true

if [ $STATUS -eq 0 ]; then
    echo "✓ macOS UI test target ($ACTION) succeeded (full log: $LOG_PATH)"
else
    echo "✗ macOS UI test target ($ACTION) failed (full log: $LOG_PATH)"
fi
exit $STATUS

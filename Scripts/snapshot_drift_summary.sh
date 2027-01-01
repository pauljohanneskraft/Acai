#!/usr/bin/env bash
# Writes two tables to the CI job summary: what each journey of an iOS shard cost, and the `.drift`
# files ScreenshotComparator writes beside every capture, so a red run names what moved and by how
# much without anyone downloading an artifact. Reads files rather than the build log: neither stdout
# nor XCTActivity survives a `-parallel-testing-enabled` run's console output.
set -euo pipefail

cd "$(dirname "$0")/.." || exit 1
OUT="${GITHUB_STEP_SUMMARY:-/dev/stdout}"

# Where the iOS UI-test jobs write their result bundle; the other jobs that run this have none.
RESULTS="App/TestResults.xcresult"

if [ -d "$RESULTS" ]; then
    # Falls back to the formatted `duration`, such as "1m 12s", where the exact one is missing.
    DURATIONS=$(xcrun xcresulttool get test-results tests --path "$RESULTS" --compact | jq -r '
        def seconds: .durationInSeconds // ([
            (.duration // "") | scan("([0-9.]+) *(h|ms|m|s)") | (.[0] | tonumber) * {h: 3600, m: 60, s: 1, ms: 0.001}[.[1]]
        ] | add // 0);
        [.testNodes[] | recurse(.children[]?) | select(.nodeType == "Test Case")
            | {name: (.nodeIdentifier // .name), seconds: seconds, result}]
        | sort_by(-.seconds)[] | [.name, .seconds, .result] | @tsv' || true)
    {
        echo "### Journey wall time"
        echo
        if [ -z "$DURATIONS" ]; then
            echo "No journey times could be read from the result bundle."
        else
            echo "| Journey | Seconds | Result |"
            echo "|---|---:|---|"
            echo "$DURATIONS" | awk -F'\t' '
                { printf "| `%s` | %.1f | %s |\n", $1, $2, $3; total += $2 }
                END { printf "| **Total** | %.1f | |\n", total }'
        fi
        echo
    } | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
fi

# Wherever the comparator's `outputDirectory` resolved to on this platform.
ROOTS=("/private/tmp/AcaiUITestSnapshots" "App/AcaiUITests/__RecordedSnapshots__" "Tests/AcaiWidgetTests/__RecordedSnapshots__")

# Each `.drift` line plus its root, where that state's `.captured.png` would be; one row per state.
DRIFTS=$(for ROOT in "${ROOTS[@]}"; do
    [ -d "$ROOT" ] || continue
    while IFS= read -r FILE; do
        LINE=$(cat "$FILE")
        if [ -n "$LINE" ]; then printf '%s %s\n' "$LINE" "$ROOT"; fi
    done < <(find "$ROOT" -name '*.drift')
done | sort -u -k1,1)

if [ -z "$DRIFTS" ]; then
    echo "No screenshot comparisons ran." >> "$OUT"
    exit 0
fi

{
    echo "### Screenshot drift"
    echo
    echo "| State | Drift | Threshold | |"
    echo "|---|---:|---:|---|"
    echo "$DRIFTS" | while read -r NAME DRIFT THRESHOLD CELLS ROOT; do
        if awk -v d="$DRIFT" -v t="$THRESHOLD" 'BEGIN { exit !(d > t) }'; then
            VERDICT="❌ over"
        elif [ -f "$ROOT/$NAME.captured.png" ]; then
            VERDICT="ok — capture differs, kept as \`$NAME.captured.png\`"
        else
            VERDICT="ok"
        fi
        # shellcheck disable=SC2016
        printf '| `%s` | %s%% (%s cells) | %s%% | %s |\n' "$NAME" "$DRIFT" "$CELLS" "$THRESHOLD" "$VERDICT"
    done
    echo
    echo "Refresh goldens with \`Scripts/snapshots_accept.sh\` once the change is intentional."
    echo
    echo "A state under its threshold uploads the committed golden's own bytes as \`<state>.png\`, so"
    echo "that file matching the golden says nothing about the run. Where the capture differed it is"
    echo "uploaded beside it as \`<state>.captured.png\` — that one is the run's real pixels."
} >> "$OUT"

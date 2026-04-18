#!/usr/bin/env bash
set -euo pipefail

STATE_FILE="$HOME/.local/share/sunshine-helper/state"
FALLBACK_PROFILE="Two Monitors"

if [ ! -f "$STATE_FILE" ] || [ ! -s "$STATE_FILE" ]; then
    echo "WARNING: state file missing or empty — using fallback profile: $FALLBACK_PROFILE" >&2
    profile="$FALLBACK_PROFILE"
else
    profile=$(cat "$STATE_FILE")
fi

if ! dms ipc call outputs setProfile "$profile"; then
    echo "ERROR: failed to restore DMS profile '$profile'" >&2
    rm -f "$STATE_FILE"
    exit 1
fi
rm -f "$STATE_FILE"
echo "Restored DMS profile: $profile" >&2

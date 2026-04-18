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

dms ipc call outputs setProfile "$profile"
rm -f "$STATE_FILE"
echo "Restored DMS profile: $profile" >&2

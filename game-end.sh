#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/.env.default"
# shellcheck source=/dev/null
[ -f "$SCRIPT_DIR/.env" ] && source "$SCRIPT_DIR/.env"

STATE_FILE="$STATE_DIR/state"

if [ ! -f "$STATE_FILE" ] || [ ! -s "$STATE_FILE" ]; then
    echo "WARNING: state file missing or empty — using fallback" >&2
    profile="$FALLBACK_PROFILE"
    real_outputs="$REAL_OUTPUTS"
else
    mapfile -t state_lines < "$STATE_FILE"
    profile="${state_lines[0]}"
    real_outputs="${state_lines[1]:-$FALLBACK_REAL_OUTPUTS}"
fi

# Turn off the dummy plug (was enabled by game-start.sh via niri IPC;
# niri IPC overrides persist through config reloads, so we must undo explicitly)
niri msg output "$DUMMY_OUTPUT" off || true

# Re-enable only the real outputs that were active before gaming
for out in $real_outputs; do
    niri msg output "$out" on || true
done

# Sync DMS state (best effort — may be a no-op if DMS already thinks this profile is active)
dms ipc call outputs setProfile "$profile" >/dev/null 2>&1 || true

rm -f "$STATE_FILE"
echo "Restored DMS profile: $profile" >&2

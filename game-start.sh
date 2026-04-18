#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/.env.default"
# shellcheck source=/dev/null
[ -f "$SCRIPT_DIR/.env" ] && source "$SCRIPT_DIR/.env"

STATE_FILE="$STATE_DIR/state"

CLIENT_W="${SUNSHINE_CLIENT_WIDTH:-$DEFAULT_CLIENT_WIDTH}"
CLIENT_H="${SUNSHINE_CLIENT_HEIGHT:-$DEFAULT_CLIENT_HEIGHT}"
CLIENT_FPS="${SUNSHINE_CLIENT_FPS:-$DEFAULT_CLIENT_FPS}"

# Save current DMS profile so game-end.sh can restore it
mkdir -p "$STATE_DIR"
active_profile=$(dms ipc call outputs status | grep "^active:" | sed 's/^active: //') || true
if [ -z "$active_profile" ] || [ "$active_profile" = "none" ]; then
    active_profile="$FALLBACK_PROFILE"
fi
active_real=$(niri msg -j outputs | jq -r \
    --arg dummy "$DUMMY_OUTPUT" \
    'to_entries[] | select(.value.logical != null and .key != $dummy) | .key' | \
    tr '\n' ' ' | sed 's/ $//')
printf '%s\n%s\n' "$active_profile" "$active_real" > "$STATE_FILE"

mode_str="${CLIENT_W}x${CLIENT_H}@${CLIENT_FPS}"
echo "Setting custom mode: $mode_str" >&2

# Use niri output IPC (temporary, not written to config) to avoid corrupting DMS profile files
# outputs.kdl is a symlink into the active profile file; writing it would corrupt the profile
niri msg output "$DUMMY_OUTPUT" custom-mode "$mode_str"
niri msg output "$DUMMY_OUTPUT" on
niri msg output "$DUMMY_OUTPUT" scale 1
niri msg output "$DUMMY_OUTPUT" position set 0 0
for out in $REAL_OUTPUTS; do
    niri msg output "$out" off
done
echo "Switched to $DUMMY_OUTPUT at $mode_str" >&2

#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/mode-select.sh"

DUMMY_OUTPUT="HDMI-A-2"
REAL_OUTPUTS=("DP-5" "DP-4")
STATE_DIR="$HOME/.local/share/sunshine-helper"
STATE_FILE="$STATE_DIR/state"
NIRI_OUTPUTS_KDL="$HOME/.config/niri/dms/outputs.kdl"

CLIENT_W="${SUNSHINE_CLIENT_WIDTH:-1920}"
CLIENT_H="${SUNSHINE_CLIENT_HEIGHT:-1080}"
CLIENT_FPS="${SUNSHINE_CLIENT_FPS:-60}"

# Save current DMS profile so game-end.sh can restore it
mkdir -p "$STATE_DIR"
active_profile=$(dms ipc call outputs status | grep "^active:" | sed 's/^active: //') || true
if [ -z "$active_profile" ] || [ "$active_profile" = "none" ]; then
    active_profile="Two Monitors"
fi
echo "$active_profile" > "$STATE_FILE"

# Get available modes for the dummy plug
modes_json=$(niri msg -j outputs | jq --arg out "$DUMMY_OUTPUT" '.[$out].modes')
if [ -z "$modes_json" ] || [ "$modes_json" = "null" ]; then
    echo "ERROR: Output $DUMMY_OUTPUT not found in niri outputs" >&2
    exit 1
fi

# Select best mode for client dimensions/fps
if ! mode_raw=$(select_mode "$modes_json" "$CLIENT_W" "$CLIENT_H" "$CLIENT_FPS"); then
    echo "ERROR: Could not select a mode for ${CLIENT_W}x${CLIENT_H}@${CLIENT_FPS}" >&2
    exit 1
fi

read -r mode_wh mode_mhz <<< "$mode_raw"
mode_str=$(format_mode "$mode_wh" "$mode_mhz")
echo "Selected mode: $mode_str" >&2

# Write niri outputs KDL — disable real monitors, enable dummy at selected mode
mkdir -p "$(dirname "$NIRI_OUTPUTS_KDL")"
{
    for out in "${REAL_OUTPUTS[@]}"; do
        printf 'output "%s" {\n    off\n}\n' "$out"
    done
    printf 'output "%s" {\n    mode "%s"\n    scale 1\n    position x=0 y=0\n}\n' \
        "$DUMMY_OUTPUT" "$mode_str"
} > "$NIRI_OUTPUTS_KDL"

# niri's config includes dms/outputs.kdl; reloading the main config picks up our changes
niri msg action load-config-file
echo "Switched to $DUMMY_OUTPUT at $mode_str" >&2

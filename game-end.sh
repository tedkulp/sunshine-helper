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

# DMS may short-circuit setProfile if it thinks the profile is already active
# (this happens because game-start.sh used niri IPC, not DMS, to switch outputs)
# Always follow with a direct niri reload so the KDL is actually applied
dms ipc call outputs setProfile "$profile" 2>/dev/null || true
# game-start.sh used `niri msg output <name> off` which persists across config reloads;
# explicitly re-enable the real outputs before reloading so niri can apply the profile KDL
niri msg output DP-5 on || true
niri msg output DP-4 on || true
# niri's config includes dms/outputs.kdl (a symlink to the profile KDL);
# reloading forces niri to apply the uncorrupted profile regardless of DMS state
niri msg action load-config-file
rm -f "$STATE_FILE"
echo "Restored DMS profile: $profile" >&2

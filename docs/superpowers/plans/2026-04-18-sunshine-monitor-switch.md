# Sunshine Monitor Switch Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Two bash scripts that switch niri's active outputs to an HDMI dummy plug when a Sunshine game session starts, and restore the previous DankMaterialShell monitor profile when the session ends.

**Architecture:** `game-start.sh` saves the active DMS profile name, selects the best-matching mode on HDMI-A-2 from `SUNSHINE_CLIENT_WIDTH/HEIGHT/FPS`, writes a custom `~/.config/niri/dms/outputs.kdl` disabling DP-5 and DP-4, then reloads niri. `game-end.sh` reads the saved profile and calls `dms ipc call outputs setProfile` which rewrites the KDL and reloads niri automatically. Mode selection logic lives in `lib/mode-select.sh` for testability.

**Tech Stack:** bash, jq 1.8 (JSON parsing of niri output), `niri msg` IPC, `dms ipc` (DankMaterialShell IPC)

---

## File Map

| File | Action | Purpose |
|------|--------|---------|
| `lib/mode-select.sh` | Create | `select_mode()` and `format_mode()` — pure functions, no external calls |
| `game-start.sh` | Create | Save DMS profile, pick mode, write KDL, reload niri |
| `game-end.sh` | Create | Read saved profile, call `dms ipc call outputs setProfile`, clean state |
| `tests/test-mode-select.sh` | Create | Unit tests for mode selection and formatting logic |

**Key facts about the environment:**
- `niri msg -j outputs` returns a JSON object keyed by output name. Refresh rates are in **millihertz** (e.g. `60000` = 60 Hz, `144001` = 144.001 Hz).
- niri KDL mode strings use Hz with 3 decimal places: `"1920x1080@60.000"`, `"3440x1440@144.001"`.
- The dummy plug is `HDMI-A-2`. Real monitors are `DP-5` (top) and `DP-4` (bottom, Sceptre O34).
- DMS auto-generates `~/.config/niri/dms/outputs.kdl`. Writing it and calling `niri msg action reload-config` is exactly how DMS controls niri outputs.
- `dms ipc call outputs setProfile <name>` rewrites the KDL **and** reloads niri — no manual reload needed on restore.
- `SUNSHINE_CLIENT_FPS` is an integer (e.g. `60`, `120`).

---

### Task 1: Mode selection library and tests

**Files:**
- Create: `lib/mode-select.sh`
- Create: `tests/test-mode-select.sh`

- [ ] **Step 1: Write the failing tests**

```bash
mkdir -p tests
```

Create `tests/test-mode-select.sh`:

```bash
#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/mode-select.sh"

pass=0; fail=0

assert_eq() {
    local desc="$1" expected="$2" actual="$3"
    if [ "$expected" = "$actual" ]; then
        echo "PASS: $desc"
        (( pass++ )) || true
    else
        echo "FAIL: $desc"
        echo "  expected: [$expected]"
        echo "  actual:   [$actual]"
        (( fail++ )) || true
    fi
}

MODES='[
  {"width":1920,"height":1080,"refresh_rate":60000,"is_preferred":true},
  {"width":1920,"height":1080,"refresh_rate":75001,"is_preferred":false},
  {"width":1920,"height":1080,"refresh_rate":119879,"is_preferred":false},
  {"width":2560,"height":1440,"refresh_rate":59951,"is_preferred":false},
  {"width":1280,"height":720,"refresh_rate":60000,"is_preferred":false}
]'

# Exact WxH match — picks highest fps not exceeding client fps
result=$(select_mode "$MODES" 1920 1080 60)
assert_eq "exact 1920x1080@60: picks 60000" "1920x1080 60000" "$result"

# 75001mHz = 75.001Hz > 75fps (75000mHz) — excluded; only 60000 qualifies
result=$(select_mode "$MODES" 1920 1080 75)
assert_eq "exact 1920x1080@75: 75001mHz exceeds limit, picks 60000" "1920x1080 60000" "$result"

# Client fps 120 → 120000mHz; 119879 <= 120000 and is highest qualifying
result=$(select_mode "$MODES" 1920 1080 120)
assert_eq "exact 1920x1080@120: picks 119879" "1920x1080 119879" "$result"

# No exact match — closest to 2560x1600 by area is 2560x1440 (area diff 409600 vs 2022400)
result=$(select_mode "$MODES" 2560 1600 60)
assert_eq "no exact match 2560x1600: closest is 2560x1440@59951" "2560x1440 59951" "$result"

# All modes at resolution exceed client fps → fallback to lowest fps
result=$(select_mode "$MODES" 1920 1080 30)
assert_eq "all modes exceed 30fps: fallback to lowest (60000)" "1920x1080 60000" "$result"

# format_mode: millihertz → Hz string with 3 decimal places
result=$(format_mode "1920x1080" 60000)
assert_eq "format 60000mHz" "1920x1080@60.000" "$result"

result=$(format_mode "3440x1440" 144001)
assert_eq "format 144001mHz" "3440x1440@144.001" "$result"

result=$(format_mode "3440x1440" 59999)
assert_eq "format 59999mHz" "3440x1440@59.999" "$result"

echo ""
echo "Results: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
```

- [ ] **Step 2: Run to verify they fail**

```bash
cd /home/ted/src/sunshine-helper
bash tests/test-mode-select.sh
```

Expected: error `lib/mode-select.sh: No such file or directory`

- [ ] **Step 3: Create lib/mode-select.sh**

```bash
mkdir -p lib
```

Create `lib/mode-select.sh`:

```bash
#!/usr/bin/env bash

# select_mode MODES_JSON CLIENT_W CLIENT_H CLIENT_FPS
#
# Prints "WIDTHxHEIGHT REFRESH_MHZ" for the best matching mode.
# MODES_JSON: JSON array from: niri msg -j outputs | jq '."OUTPUT_NAME".modes'
# CLIENT_FPS: integer Hz
#
# Resolution matching: exact WxH first; if none, closest by pixel area
#   with aspect-ratio distance as tiebreaker.
# FPS matching: highest refresh_rate <= CLIENT_FPS*1000; if all exceed,
#   fallback to lowest available.
select_mode() {
    local modes_json="$1"
    local client_w="$2"
    local client_h="$3"
    local client_fps="$4"
    local client_fps_mhz=$(( client_fps * 1000 ))

    local candidates
    candidates=$(printf '%s' "$modes_json" | jq \
        --argjson w "$client_w" --argjson h "$client_h" \
        '[.[] | select(.width == $w and .height == $h)]')

    if [ "$(printf '%s' "$candidates" | jq 'length')" -eq 0 ]; then
        local best_wh
        best_wh=$(printf '%s' "$modes_json" | jq -r \
            --argjson cw "$client_w" --argjson ch "$client_h" \
            '[group_by([.width,.height])[] |
              {w: .[0].width, h: .[0].height,
               area_diff: ((.[0].width * .[0].height) - ($cw * $ch) | fabs),
               ar_diff: ((.[0].width / .[0].height) - ($cw / $ch) | fabs)}] |
             sort_by([.area_diff, .ar_diff]) | .[0] | "\(.w) \(.h)"')

        local best_w best_h
        read -r best_w best_h <<< "$best_wh"

        candidates=$(printf '%s' "$modes_json" | jq \
            --argjson w "$best_w" --argjson h "$best_h" \
            '[.[] | select(.width == $w and .height == $h)]')
    fi

    printf '%s' "$candidates" | jq -r \
        --argjson max_mhz "$client_fps_mhz" \
        '([.[] | select(.refresh_rate <= $max_mhz)] | sort_by(.refresh_rate) | last) //
         (sort_by(.refresh_rate) | first) |
         "\(.width)x\(.height) \(.refresh_rate)"'
}

# format_mode WxH REFRESH_MHZ
# Prints "WxH@HH.mmm" suitable for a niri KDL mode string.
format_mode() {
    local wh="$1"
    local mhz="$2"
    local hz_int=$(( mhz / 1000 ))
    local hz_frac=$(( mhz % 1000 ))
    printf "%s@%d.%03d\n" "$wh" "$hz_int" "$hz_frac"
}
```

- [ ] **Step 4: Run tests to verify they pass**

```bash
bash tests/test-mode-select.sh
```

Expected:
```
PASS: exact 1920x1080@60: picks 60000
PASS: exact 1920x1080@75: 75001mHz exceeds limit, picks 60000
PASS: exact 1920x1080@120: picks 119879
PASS: no exact match 2560x1600: closest is 2560x1440@59951
PASS: all modes exceed 30fps: fallback to lowest (60000)
PASS: format 60000mHz
PASS: format 144001mHz
PASS: format 59999mHz

Results: 8 passed, 0 failed
```

- [ ] **Step 5: Commit**

```bash
cd /home/ted/src/sunshine-helper
git init
git add lib/mode-select.sh tests/test-mode-select.sh
git commit -m "feat: add mode selection library with unit tests"
```

---

### Task 2: game-start.sh

**Files:**
- Create: `game-start.sh`

- [ ] **Step 1: Create game-start.sh**

```bash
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
active_profile=$(dms ipc call outputs status | grep "^active:" | sed 's/^active: //')
if [ -z "$active_profile" ]; then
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
mode_raw=$(select_mode "$modes_json" "$CLIENT_W" "$CLIENT_H" "$CLIENT_FPS")
if [ -z "$mode_raw" ]; then
    echo "ERROR: Could not select a mode for ${CLIENT_W}x${CLIENT_H}@${CLIENT_FPS}" >&2
    exit 1
fi

read -r mode_wh mode_mhz <<< "$mode_raw"
mode_str=$(format_mode "$mode_wh" "$mode_mhz")
echo "Selected mode: $mode_str" >&2

# Write niri outputs KDL — disable real monitors, enable dummy at selected mode
{
    for out in "${REAL_OUTPUTS[@]}"; do
        printf 'output "%s" {\n    off\n}\n' "$out"
    done
    printf 'output "%s" {\n    mode "%s"\n    scale 1\n    position x=0 y=0\n}\n' \
        "$DUMMY_OUTPUT" "$mode_str"
} > "$NIRI_OUTPUTS_KDL"

niri msg action reload-config
echo "Switched to $DUMMY_OUTPUT at $mode_str" >&2
```

- [ ] **Step 2: Make executable**

```bash
chmod +x /home/ted/src/sunshine-helper/game-start.sh
```

- [ ] **Step 3: Smoke test**

```bash
SUNSHINE_CLIENT_WIDTH=1920 SUNSHINE_CLIENT_HEIGHT=1080 SUNSHINE_CLIENT_FPS=60 \
    bash -x /home/ted/src/sunshine-helper/game-start.sh
```

Expected output on stderr:
```
Selected mode: 1920x1080@60.000
Switched to HDMI-A-2 at 1920x1080@60.000
```

Verify niri switched:

```bash
niri msg -j outputs | jq 'to_entries[] | {name:.key, active:(.value.logical != null)}'
```

Expected: `HDMI-A-2` has `"active": true`; `DP-5` and `DP-4` have `"active": false` (null logical).

- [ ] **Step 4: Verify state file was written**

```bash
cat ~/.local/share/sunshine-helper/state
```

Expected: `Two Monitors` (or whatever the active DMS profile was)

- [ ] **Step 5: Commit**

```bash
cd /home/ted/src/sunshine-helper
git add game-start.sh
git commit -m "feat: add game-start.sh"
```

---

### Task 3: game-end.sh

**Files:**
- Create: `game-end.sh`

- [ ] **Step 1: Create game-end.sh**

```bash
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
```

- [ ] **Step 2: Make executable**

```bash
chmod +x /home/ted/src/sunshine-helper/game-end.sh
```

- [ ] **Step 3: Smoke test (run while in gaming mode from Task 2 Step 3)**

```bash
bash -x /home/ted/src/sunshine-helper/game-end.sh
```

Expected stderr: `Restored DMS profile: Two Monitors`

Expected: niri switches back to DP-5 + DP-4 layout.

- [ ] **Step 4: Verify state file deleted and monitors restored**

```bash
[ ! -f ~/.local/share/sunshine-helper/state ] && echo "OK: state file gone"
niri msg -j outputs | jq 'to_entries[] | {name:.key, active:(.value.logical != null)}'
```

Expected: DP-5 and DP-4 active, HDMI-A-2 inactive.

- [ ] **Step 5: Test missing state file fallback**

```bash
rm -f ~/.local/share/sunshine-helper/state
bash /home/ted/src/sunshine-helper/game-end.sh
```

Expected stderr: warning line, then `Restored DMS profile: Two Monitors` — no error exit.

- [ ] **Step 6: Commit**

```bash
cd /home/ted/src/sunshine-helper
git add game-end.sh
git commit -m "feat: add game-end.sh"
```

---

### Task 4: End-to-end validation

No new files.

- [ ] **Step 1: Run unit tests**

```bash
bash /home/ted/src/sunshine-helper/tests/test-mode-select.sh
```

Expected: `Results: 8 passed, 0 failed`

- [ ] **Step 2: Full cycle — common 1080p/60fps case**

```bash
SUNSHINE_CLIENT_WIDTH=1920 SUNSHINE_CLIENT_HEIGHT=1080 SUNSHINE_CLIENT_FPS=60 \
    bash /home/ted/src/sunshine-helper/game-start.sh
```

Check: HDMI-A-2 active at 1920x1080@60.000.

```bash
bash /home/ted/src/sunshine-helper/game-end.sh
```

Check: DP-5 and DP-4 restored, state file gone.

- [ ] **Step 3: Full cycle — unmatched resolution (client requests 2560x1600)**

```bash
SUNSHINE_CLIENT_WIDTH=2560 SUNSHINE_CLIENT_HEIGHT=1600 SUNSHINE_CLIENT_FPS=60 \
    bash /home/ted/src/sunshine-helper/game-start.sh
```

Expected: script selects the nearest available resolution (likely 2560x1440@59.951 or 1920x1200 depending on dummy plug's EDID). Verify via stderr output.

```bash
bash /home/ted/src/sunshine-helper/game-end.sh
```

- [ ] **Step 4: Final commit if any fixups were made**

```bash
cd /home/ted/src/sunshine-helper
git status
# commit any remaining changes
```

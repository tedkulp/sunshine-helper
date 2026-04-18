# Sunshine Monitor Switch — Design Spec

## Overview

Two bash scripts that switch niri's active outputs when a Sunshine game session starts and ends.
The user has two 3440x1440 DisplayPort monitors (DP-4, DP-5) and an HDMI dummy plug (HDMI-A-2,
reported as AOC28E850.HDR) used exclusively for remote gaming.

DankMaterialShell (DMS) manages niri's output config by writing
`~/.config/niri/dms/outputs.kdl` and triggering a config reload. These scripts temporarily
take ownership of that file during a gaming session, then hand control back to DMS on exit.

---

## Scripts

### `game-start.sh`

Located at `/home/ted/src/sunshine-helper/game-start.sh`. Invoked manually (or as a
Sunshine prep command) before launching a game.

**Steps:**

1. Create `~/.local/share/sunshine-helper/` if it does not exist.
2. Query the active DMS profile via `dms ipc call outputs status`, parse the `active:` line,
   and write the profile name to `~/.local/share/sunshine-helper/state`.
3. Query `niri msg -j outputs` to get the list of available modes for `HDMI-A-2`.
   Refresh rates are reported in millihertz (e.g. `60000` = 60 Hz).
4. **Mode matching** using `SUNSHINE_CLIENT_WIDTH`, `SUNSHINE_CLIENT_HEIGHT`,
   `SUNSHINE_CLIENT_FPS`:
   - Find modes with an exact WxH match. If none, find the closest by pixel area,
     using aspect-ratio distance as a tiebreaker.
   - Among candidate modes at the winning resolution, pick the one with the highest
     refresh rate that does not exceed `SUNSHINE_CLIENT_FPS`. If all modes exceed
     client FPS, pick the lowest available.
5. Write `~/.config/niri/dms/outputs.kdl`:
   ```
   output "DP-5" { off }
   output "DP-4" { off }
   output "HDMI-A-2" { mode "WxH@Hz"; scale 1; position x=0 y=0 }
   ```
6. Run `niri msg action reload-config`.

### `game-end.sh`

Located at `/home/ted/src/sunshine-helper/game-end.sh`. Invoked after the game exits.

**Steps:**

1. Read the saved profile name from `~/.local/share/sunshine-helper/state`.
   If the file is missing or empty, log a warning and fall back to `"Two Monitors"`.
2. Run `dms ipc call outputs setProfile <profile_name>`.
   DMS rewrites `dms/outputs.kdl` and reloads niri automatically.
3. Delete `~/.local/share/sunshine-helper/state`.

---

## State File

| Path | `~/.local/share/sunshine-helper/state` |
|------|----------------------------------------|
| Format | Plain text, one line: the DMS profile name |
| Lifetime | Created by `game-start.sh`, deleted by `game-end.sh` |
| Missing file fallback | `game-end.sh` defaults to `"Two Monitors"` |

---

## Key Constraints

- `niri msg -j outputs` refresh rates are in **millihertz** — divide by 1000 for the mode string.
- DMS's `setProfile` both rewrites `dms/outputs.kdl` and reloads niri — no manual reload needed on restore.
- Scripts are standalone; Sunshine environment variables (`SUNSHINE_CLIENT_WIDTH`,
  `SUNSHINE_CLIENT_HEIGHT`, `SUNSHINE_CLIENT_FPS`) are only available in `game-start.sh`
  when invoked as a Sunshine prep command. For manual testing, export them beforehand.

---

## Out of Scope

- Registering these as Sunshine global prep commands (deferred to later).
- Creating a DMS "Gaming" profile (not flexible enough for dynamic resolution matching).
- Per-app resolution overrides.

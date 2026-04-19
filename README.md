# sunshine-helper

Shell scripts that integrate [Sunshine](https://github.com/LizardByte/Sunshine) game streaming with the [niri](https://github.com/YaLTeR/niri) Wayland compositor and [Dank Material Shell (DMS)](https://gitlab.com/dms-project/dms) monitor profiles.

When a Sunshine streaming session starts, the scripts switch your HDMI dummy plug to the client's requested resolution and refresh rate, and disable your real monitors so the compositor presents a clean virtual display to the stream. When the session ends, everything is restored.

## How it works

Sunshine supports "command preparations" and "command endings" — shell commands run before and after a streaming session. These scripts plug into those hooks.

**Session start (`game-start.sh`):**
1. Saves the current DMS monitor profile and list of active real outputs to `~/.local/share/sunshine-helper/state`
2. Queries niri for available modes on the dummy plug
3. Selects the best matching mode for the client's requested resolution and FPS
4. Applies the mode to the dummy plug via niri IPC and turns it on
5. Turns off all configured real monitors via niri IPC

**Session end (`game-end.sh`):**
1. Reads saved state to determine which outputs and profile were active
2. Turns off the dummy plug
3. Re-enables the real monitors that were active before the session
4. Restores the DMS profile via `dms ipc call`

## Mode selection

`lib/mode-select.sh` implements the mode matching logic:

- **Resolution:** Prefers an exact width×height match. If none exists, picks the closest by pixel area, using aspect-ratio distance as a tiebreaker.
- **Refresh rate:** From the matching resolution, picks the highest refresh rate at or below the client's requested FPS (in millihertz). If all available rates exceed the request, falls back to the lowest available.

## Requirements

- [niri](https://github.com/YaLTeR/niri) Wayland compositor
- [Dank Material Shell (DMS)](https://gitlab.com/dms-project/dms) for monitor profile management
- `jq` for JSON parsing
- An HDMI dummy plug connected to a separate output

## Installation

1. Clone this repo somewhere permanent (e.g. `~/.local/share/sunshine-helper-scripts` or anywhere you like).

2. Copy `.env.default` to `.env` and edit it for your setup:

   ```bash
   cp .env.default .env
   $EDITOR .env
   ```

   Key variables:

   | Variable | Description |
   |---|---|
   | `DUMMY_OUTPUT` | Output name of your HDMI dummy plug (find it with `niri msg outputs`) |
   | `REAL_OUTPUTS` | Space-separated output names to disable during streaming |
   | `FALLBACK_PROFILE` | DMS profile to restore if no saved state is found |
   | `STATE_DIR` | Directory for runtime state files (default: `~/.local/share/sunshine-helper`) |

3. In the Sunshine web UI, set the application's **Command Preparations**:

   - **Do command:** `/path/to/game-start.sh`
   - **Undo command:** `/path/to/game-end.sh`

   Or configure them as global preparations under **Configuration → General**.

## Running tests

```bash
bash tests/test-mode-select.sh
```

## Design notes

Output changes are applied exclusively via `niri msg output` (runtime IPC) and never by editing `outputs.kdl` directly. This is intentional: `outputs.kdl` is a symlink into the active DMS profile file, so writing to it would corrupt the profile on disk.

The state file stores both the active DMS profile name and the list of real outputs that were actually on at session start. This means `game-end.sh` only re-enables outputs that were genuinely active — it won't turn on a monitor that was already off before the stream started.

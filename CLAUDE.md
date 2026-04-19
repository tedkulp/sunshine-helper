# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this project does

Shell scripts that act as Sunshine game-streaming prep/cleanup hooks on a niri Wayland compositor. When a streaming session starts, `game-start.sh` saves display state, switches the HDMI dummy plug to the client's requested resolution/fps, and disables real monitors. When the session ends, `game-end.sh` restores real monitors and the previous DMS profile.

## Running tests

```bash
bash tests/test-mode-select.sh
```

## Configuration

Copy `.env.default` to `.env` and override as needed. `.env` is gitignored. Scripts source `.env.default` first, then `.env` if present.

Key variables: `DUMMY_OUTPUT`, `REAL_OUTPUTS`, `FALLBACK_PROFILE`, `STATE_DIR`.

## Architecture

- `game-start.sh` — Sunshine "command preparations" hook. Reads `SUNSHINE_CLIENT_WIDTH/HEIGHT/FPS` env vars, queries niri IPC for available modes on the dummy plug, calls `select_mode` to pick the best mode, applies it via `niri msg output`, and persists state to `$STATE_DIR/state`.
- `game-end.sh` — Sunshine "command ending" hook. Reads saved state, re-enables real outputs, and restores the DMS profile via `dms ipc call`.
- `lib/mode-select.sh` — Pure functions: `select_mode` (jq-based mode matching) and `format_mode` (millihertz → `WxH@HH.mmm` string). No side effects; sourced by both hooks.
- `tests/test-mode-select.sh` — Inline test runner for `lib/mode-select.sh`.

## Dependencies

- `niri` — Wayland compositor; used for output IPC (`niri msg output`, `niri msg -j outputs`)
- `jq` — JSON processing for niri output queries
- `dms` — Dank Material Shell; manages named monitor profiles (`dms ipc call outputs`)

## niri IPC vs config

Output changes are applied via `niri msg output` (runtime IPC), never by editing `outputs.kdl`, because `outputs.kdl` is a symlink into the active DMS profile file — writing it would corrupt the profile.

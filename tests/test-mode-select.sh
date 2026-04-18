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

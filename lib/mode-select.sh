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

    if [ "$(printf '%s' "$candidates" | jq 'length')" -eq 0 ]; then
        echo "select_mode: no modes available" >&2
        return 1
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

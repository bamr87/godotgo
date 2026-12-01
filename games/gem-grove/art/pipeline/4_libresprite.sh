#!/usr/bin/env bash
# Step 4 (LibreSprite): key out the background of every Pyxel frame and the
# TIC-80 prop sheet, then pack the frames into sprite sheets with JSON data.
#
#   pipeline/4_libresprite.sh <libresprite> <art_dir>
set -euo pipefail
ls_bin="$1"
art="$(cd "$2" && pwd)"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
frames="$art/out/frames"
keyed="$art/out/keyed"
sheets="$art/out/sheets"
mkdir -p "$keyed" "$sheets"

# Options go before the file they apply to: LibreSprite reads them in order.
key() { # in.png out.png [extra libresprite args...]
	local in="$1" out="$2"
	shift 2
	"$ls_bin" -b "$@" "$in" --script "$here/4_libresprite_key.js" --sheet "$out" 2>&1 | grep '^libresprite:' || true
}

for f in "$frames"/*.png; do
	key "$f" "$keyed/$(basename "$f")" >/dev/null
done
echo "libresprite: keyed $(ls "$keyed" | wc -l) frames"

# TIC-80's whole 128x128 tile sheet; the four props are its first four 16x16
# cells. (LibreSprite 1.3's batch mode ignores --crop and --sheet-type, so the
# sheets keep their native size and stack frames vertically; the JSON data
# says where each frame is, and Godot reads that rather than assuming a layout.)
key "$art/tic80/props_tic.png" "$sheets/props.png"

pack() { # name frame...
	local name="$1"
	shift
	"$ls_bin" -b --format json-array \
		--sheet "$sheets/$name.png" --data "$sheets/$name.json" "$@" >/dev/null 2>&1
	echo "libresprite: packed $name ($# frames)"
}
k="$keyed"
pack hero "$k/hero_down_a.png" "$k/hero_down_b.png" "$k/hero_up_a.png" "$k/hero_up_b.png" \
	"$k/hero_right_a.png" "$k/hero_right_b.png" "$k/hero_left_a.png" "$k/hero_left_b.png"
pack slime "$k/slime_a.png" "$k/slime_b.png"
pack gem "$k/gem_a.png" "$k/gem_b.png"
pack heart "$k/heart_a.png"

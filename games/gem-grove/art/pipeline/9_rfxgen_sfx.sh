#!/usr/bin/env bash
# Step 9 (rFXGen): generate the sound effects from rFXGen's presets.
#
#   pipeline/9_rfxgen_sfx.sh <rfxgen> <audio_dir>
#
# rFXGen randomises within each preset, so every run gives a new variation of
# the same kind of sound; keep the ones you like.
set -euo pipefail
cd "$2"
for pair in gem:coin hurt:hit win:powerup attack:laser dash:jump; do
	name="${pair%%:*}"
	preset="${pair##*:}"
	"$1" --generate "$preset" --format 22050,16,1 --output "$name.wav" >/dev/null 2>&1
	[ -s "$name.wav" ] && echo "rfxgen: $name.wav from the $preset preset"
done

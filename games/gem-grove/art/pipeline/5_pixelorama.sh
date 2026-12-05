#!/usr/bin/env bash
# Step 5 (Pixelorama): export the game icon, the hero's front frame at 8x, with
# Pixelorama's command-line exporter.
#
#   pipeline/5_pixelorama.sh <Pixelorama.x86_64> <art_dir> <out.png>
#
# Pixelorama writes the file and then, once it has session backups from an
# earlier run, stays open instead of quitting, so this waits for the file and
# stops it.
set -uo pipefail
out="$3"
# An existing file makes the exporter wait for an overwrite confirmation.
rm -f "$out"
"$1" --headless -- "$(cd "$2" && pwd)/out/keyed/hero_down_a.png" --export --scale 8 --output "$out" >/dev/null 2>&1 &
pid=$!
for _ in $(seq 120); do
	[ -s "$out" ] && break
	kill -0 "$pid" 2>/dev/null || break
	sleep 0.5
done
sleep 1
kill "$pid" 2>/dev/null
wait "$pid" 2>/dev/null
[ -s "$out" ] || { echo "pixelorama: no export written" >&2; exit 1; }
echo "pixelorama: exported $out"

#!/usr/bin/env bash
# Copies the pipeline's finished images from art/out into the game's assets/,
# where the maps and scenes reference them.
#
#   pipeline/0_install.sh <game_dir>
set -euo pipefail
g="$(cd "$1" && pwd)"
mkdir -p "$g/assets/sprites" "$g/assets/tiles"
cp "$g"/art/out/sheets/{hero,slime,gem,heart}.{png,json} "$g/assets/sprites/"
cp "$g/art/out/sheets/props.png" "$g/art/out/terrain.png" "$g/assets/tiles/"
cp "$g/art/out/icon.png" "$g/icon.png"
echo "install: sprites, tiles and icon copied into $(basename "$g")"

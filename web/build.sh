#!/bin/sh
# Build the browser version. Usage: web/build.sh <godot binary> <output folder>
# Needs Godot's web export templates installed.
set -e
cd "$(dirname "$0")/.."
out=$(mkdir -p "$2" && cd "$2" && pwd)
"$1" --headless --path . --export-release Web "$out/index.html"
gzip -9c "$out/index.wasm" > "$out/engine.bin"
mv "$out/index.pck" "$out/game.bin"
rm "$out/index.wasm"
cp web/index.html "$out/index.html"

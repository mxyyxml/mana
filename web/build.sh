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
# Godot restarts looping sounds from script, which leaves gaps in the engine note several
# times a second. Let the browser loop them. Our loops all run the whole length of the sound.
from='this._source.buffer=this.getSample().getAudioBuffer();'
grep -qF "$from" "$out/index.js" || { echo "index.js has changed: check that sounds still loop" >&2; exit 1; }
sed -i.bak "s/$from/&this._source.loop=this.getSample().loopMode===\"forward\";/g" "$out/index.js"
rm "$out/index.js.bak"

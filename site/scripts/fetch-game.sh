#!/bin/sh
# Build the game for the web (ReleaseSmall) and copy the artifacts into
# site/public/game so Vite serves them as static assets.
set -eu

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

zig build -Dtarget=wasm32-emscripten -Doptimize=ReleaseSmall

mkdir -p site/public/game
for f in brickade.html brickade.js brickade.wasm brickade.data; do
  if [ -f "zig-out/web/$f" ]; then
    cp "zig-out/web/$f" site/public/game/
  fi
done

echo "Game artifacts copied to site/public/game/"
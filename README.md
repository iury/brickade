# BRICKADE

A full-retro breakout in the spirit of Arkanoid, written in Zig with raylib.
Runs natively and in the browser via WebAssembly. Every pixel is drawn in
code — there are no image assets in the game.

**▶ Play now: [brickade.bitzero.com.br](https://brickade.bitzero.com.br)**

![BRICKADE title screen](screenshot.png)

- 16 levels: 12 handcrafted stages plus four stacked boss fights
  (stages 4, 8, 12 and 16)
- 12 power-ups: seven good, four curses and a gamble
- 7 brick types, including two-hit tough, indestructible steel,
  chain-detonating explosives, sliding movers, gift bricks and bumpers
- Difficulty select (Easy / Normal / Hard) scales power-up drop rates
- Medals, high scores and stage select, persisted across sessions
- Procedurally synthesized sound effects; CC0 chiptune soundtrack
- Keyboard, gamepad and touch support

## Requirements

- **Zig 0.17.1+** — dependencies ([raylib-zig 6.2](https://github.com/raylib-zig/raylib-zig)
  and emscripten) are declared in `build.zig.zon` and fetched automatically
  on the first build.
- **Node 20.19+ / 22.12+** — only for the website in `site/`.

## Build & run (native)

```sh
zig build run          # build and launch
zig build test         # headless unit tests for the pure-logic modules
```

The binary lands in `zig-out/bin/brickade`.

On Linux, raylib's cached GLFW source may need a one-line bounds-check patch
(for keyboards that expose an absolute axis, GLFW issue #2922). If the game
panics with `index -199 out of bounds for type 'int[512]'`, run:

```sh
tools/apply-glfw-oob-patch.sh   # re-apply after any cache wipe
```

## Web build (WebAssembly)

```sh
zig build -Dtarget=wasm32-emscripten -Doptimize=ReleaseSmall
# → zig-out/web/brickade.{html,js,wasm}
```

emsdk is a declared dependency and raylib-zig resolves it automatically —
no need to source `emsdk_env.sh` (the build prints a hint about it, but it
is informational only). `ReleaseSmall` keeps the wasm around 10 MB.

Serve `zig-out/web/` with any static file server and open `brickade.html`.

## Website

`site/` is a Vite + React static site: playable-in-browser hero, controls
reference, how-to-play, power-up list, brick bestiary, music credits and
about. It embeds the wasm build in an iframe.

```sh
cd site
npm install
npm run game     # builds the wasm (ReleaseSmall) into site/public/game/
npm run dev      # dev server
npm run build    # static output in dist/
```

See [`site/README.md`](site/README.md) for details. Deploy by serving
`dist/` at the root of a domain; the SEO tags (canonical, Open Graph,
JSON-LD, sitemap) are pinned to `https://brickade.bitzero.com.br`.

## Controls

| Action          | Keyboard            | Gamepad               | Touch                        |
| --------------- | ------------------- | --------------------- | ---------------------------- |
| Move paddle     | ← / → or A / D      | Left stick or d-pad   | Hold ◀ ▶ on-screen tiles     |
| Navigate menus  | ↑ / ↓ or W / S      | d-pad                 | Tap tiles and buttons        |
| Launch / confirm| Space, X or Enter   | Any face button       | Tap anywhere off the buttons |
| Pause           | P or Esc            | Start                 | ⏸ on-screen button           |
| Fullscreen      | —                   | —                     | ⛶ on-screen button           |

## How it is organized

- `src/game.zig` — pure game logic (no raylib): state machine, scoring,
  power-ups, boss phases
- `src/levels.zig` — stage layouts
- `src/save.zig` — persistence model: medals, high score, JSON codec
- `src/physics.zig` — ball / paddle / brick collision math
- `src/render.zig` — all drawing: procedural pixels, starfield, HUD
- `src/touchui.zig` — touch UI layout and hit-testing: on-screen button and
  movement-tile rects (the single source of truth shared by render and
  input), per-touchpoint tracking, tap/hold resolution (pure, unit-tested)
- `src/audio.zig`, `src/audio_synth.zig` — music playback and procedural
  SFX synthesis
- `src/main.zig` — window, input wiring, main loop
- `src/tests.zig` — unit tests (`zig build test`)
- `src/music/` — CC0 tracks and `CREDITS.txt`
- `web/shell.html` — emscripten HTML shell (page chrome, mobile CSS)
- `web/fullscreen.js` — emscripten JS library: fullscreen / orientation /
  wake-lock interop behind the on-screen button
- `tools/` — cache patch helper (GLFW bounds check)
- `SPEC.md` — the design spec

## Credits

- Music: Juhani Junkala (SubspaceAudio), CC0 1.0 — see
  [`src/music/CREDITS.txt`](src/music/CREDITS.txt)
- Built with [raylib](https://www.raylib.com) and
  [raylib-zig](https://github.com/raylib-zig/raylib-zig)
- BRICKADE is an original name, made in the spirit of Taito's ARKANOID
  (a trademark of Taito Corp.)

## License

[MIT](LICENSE) © 2026 Iury Ramos Garcia. Music tracks are CC0 (see
[`src/music/CREDITS.txt`](src/music/CREDITS.txt)).

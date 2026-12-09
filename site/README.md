# BRICKADE website

Static Vite + React site for the game: playable-in-browser hero, controls,
how-to-play, power-ups, brick bestiary, music credits and about.

## Develop

```sh
npm install
npm run game   # builds the wasm game (ReleaseSmall) into public/game/
npm run dev
```

`npm run game` shells out to `zig build -Dtarget=wasm32-emscripten
-Doptimize=ReleaseSmall` in the repo root and copies `zig-out/web/*` into
`public/game/`. Run it once before `dev` or `build`; `public/game/` is
gitignored.

If emscripten is not configured in your shell, source the emsdk env first:

```sh
source ../zig-pkg/*/emsdk_env.sh
```

## Build & deploy

```sh
npm run game
npm run build   # outputs static assets to dist/
```

Serve `dist/` from any static host (the site expects to live at the root of
its domain; change `base` in `vite.config.js` if it lives under a subpath).

SEO tags (canonical, `og:url`, `og:image`, JSON-LD), `public/sitemap.xml` and
`public/robots.txt` are pinned to `https://brickade.bitzero.com.br` — update
those if the site moves.

## Structure

- `src/content.js` — all page content (power-ups, bricks, controls, tracks),
  sourced from `SPEC.md` and the game source.
- `src/index.css` — design tokens mirror the game palette in `src/render.zig`.
- `public/og.png` — social preview image (cropped from a real title-screen
  capture).
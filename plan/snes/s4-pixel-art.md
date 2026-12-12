# S4 — Pixel art & HUD

## Scope
1. Programmatic first pass: render the current smooth assets at 256×224,
   quantize to SNES palettes; conversion tooling (tiles + sprites) lives in
   `snes/tools/` and is committed.
2. BG tiles: all brick types (1-hit, tough, steel, explosive, moving,
   gift, bumper), HUD (score/high score/lives/level/active power-up
   timers), title screen, stage select grid + medal pips (gold =
   speedrun, blue = flawless, pink = champion), pause menu,
   victory/game-over screens.
3. Sprites: paddle (3 tiers + stun flash), ball (+ fireball variant), 12
   capsules (letter glyphs / skull pills / "?" pill), boss (+ minis,
   flash-only charge telegraph, dive trail, ghost translucency), lasers,
   effects (explosions, capsule drop).
4. Palette budget: mode 2 BG palette + sprite palettes; document the
   assignment.
5. The user hand-refines after the first pass.

## Validation gate
- Full visual parity checklist against the SPEC.md entity list.
- No sprite/BG palette clashes; effects readable at 60 fps.
- Boots in snes9x + ares.

## Done when
- Committed; marked `[x]` in plan/snes/PLAN.md with the commit hash.

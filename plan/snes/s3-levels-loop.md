# S3 — Levels, game loop & state machine

## Scope
1. **Level data generator**: script (`snes/tools/`, run via `zig run` or
   python) that reads `src/levels.zig` and emits `snes/src/levels_data.h`.
   Committed output plus a regeneration check in the build (drift fails
   the build).
2. Wire 16 levels (12 handcrafted + 4 boss) + the 4 stacked boss fights
   (`levels.bossFight`: fight N gates level 4N). Par bands: L1–8 = 90 s,
   L9–15 = 120 s, L16 = 180 s.
3. State machine (parity with `game.Phase`): title (difficulty + GAME
   START / STAGE SELECT + high score) → stage select (8×2 grid, medal
   pips, no unlock gating, stage pick persists across title visits) →
   playing (pause menu: CONTINUE/QUIT, QUIT banks the score) → level
   clear → next level / victory / game over. An early boss kill clears
   the level on the kill frame (no frozen beat) into the ending theme.
   Scoring, time bonus, medals (M6 parity), and the fatal-ball-loss
   forgiveness on the level-ending frame.
4. Placeholder art is fine — S4 refines it.

## Validation gate
- Playable L1→L16 loop in snes9x; stage select starts any level.
- Boss fights reachable at 4/8/12/16 with correct gates.
- Logic tests still green; generator drift check passes.

## Done when
- Committed; marked `[x]` in plan/snes/PLAN.md with the commit hash.

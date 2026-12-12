# S2 — Game logic port (host-tested)

## Scope
1. Port the pure logic to C under `snes/src/logic/`: `src/game.zig`
   (state machine, power-ups, scoring, medal tracking, the stacked boss
   fights — mixed fire, charger with catch-stun, reactive ghost,
   splitter), `src/physics.zig`, the `src/levels.zig` parser (M/G/O
   chars + `bossFight`), and the `src/save.zig` data model.
2. Same purity policy as the Zig build: no PPU/audio imports in logic
   modules. Fixed-point math where the original uses f32 — document the
   conversion and tolerances.
3. Host test harness: compile the logic with gcc and run the existing
   headless test cases as the parity spec.
4. Gate: all logic compiles clean for 65816 (vbcc) with no host-only
   assumptions (pointer size, etc.).

## Validation gate
- Host tests green, matching the Zig test results.
- `snes/build.sh` compiles the logic library for 65816 without warnings.
- Fixed-point drift check: ball speed/collision behaviour matches within
  tolerance on a scripted scenario.

## Done when
- Committed; marked `[x]` in plan/snes/PLAN.md with the commit hash.

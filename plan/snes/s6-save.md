# S6 — Save system (battery SRAM)

## Scope
1. SRAM driver: latch enable/disable ($00:8000/$00:8001), read/write with
   wait states; header SRAM bit set (done in S0, verified here).
2. Save layout: magic + version + checksum; one high score + 99 medal
   flags (speedrun/flawless × 16 levels + champion, per difficulty —
   mirrors the `src/save.zig` model). Defaults on fresh/corrupt battery.
3. Save triggers: dirty-only writes — medal earned, high score banked
   (game over, victory, or QUIT from pause). Never per frame.

## Validation gate
- Save survives an emulator restart (snes9x .srm persists); reload shows
  correct scores/medals.
- Corrupt save (flipped bytes) → clean fallback to defaults, no crash.
- Works in ares too.

## Done when
- Committed; marked `[x]` in plan/snes/PLAN.md with the commit hash.

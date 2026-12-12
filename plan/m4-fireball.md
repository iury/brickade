# M4 — Fireball & music

## Scope
1. **Fireball effect** (`src/game.zig`):
   - 10s timed effect (reuse `EffectDuration`). Re-pickup / re-trigger
     refreshes the timer.
   - Pierces one non-steel brick per hit (brick destroyed, ball continues,
     no bounce off that brick). Boss: normal bounce, **2× damage**.
     Bumper: always bounces. Steel: bounces, no pierce.
   - Earned via fireball capsule (now included in drop pools) **or**
     reaching 8× combo. Remove the old 15-brick evolution if present.
2. **Music pitch-shift** (`src/audio.zig`):
   - During effect: `rl.setMusicPitch(track, ~1.25)`; restore to 1.0 on
     expiry. Wire through the existing music API (trackFor etc.).
3. **Rendering**: fireball ball visual (flame trail/glow) in `src/render.zig`;
   SFX for pierce hits in `src/main.zig`.

## Test criteria (TDD)
- Pierce: non-steel brick destroyed, ball velocity/position continues
  through; steel and bumper bounce; boss takes 2× damage and bounces.
- Timer: 10s, refresh on re-pickup and on 8× combo trigger; expiry clears
  pierce and restores pitch.
- Combo trigger fires exactly once per reaching 8× (no repeat while combo
  persists beyond 8 without reset).
- Pitch value set/restored (test the audio-state hook, not raylib itself).

## SPEC.md updates
- Fireball section (duration, pierce rules, 2× boss damage, earn paths),
  music pitch behavior.

## Done when
- `zig build test` green, marked `[x]` in plan/PLAN.md with commit hash,
  SPEC.md updated, committed.
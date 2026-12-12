# M3 — Bumpers

## Scope
1. **Bumper brick `O`** (`src/levels.zig`, `src/physics.zig`, `src/game.zig`,
   `src/render.zig`):
   - Static circle, radius ~20, centered in its cell.
   - Ball collision: reflect off the circle normal; speed kick to
     `min(speed + 40, cap)`.
   - +25 points; counts toward combo; **no capsule drops**; never destroyed.
   - Visual: glowing ring (render.zig).
2. Fireball interaction (pre-wired for M4): bumpers always bounce —
   pierce never applies.

## Test criteria (TDD)
- Circle-vs-ball reflection: incoming velocity reflects about the contact
  normal; speed after kick = min(old+40, cap) at several speeds/angles.
- No penetration: ball never rests inside the bumper across frames.
- Scoring: +25, combo increments, no drop spawned.
- Bumper survives all hit types (ball, laser, explosion adjacency).

## SPEC.md updates
- Brick kinds table (`O`), bumper rules (bounce, kick, scoring).

## Done when
- `zig build test` green, marked `[x]` in plan/PLAN.md with commit hash,
  SPEC.md updated, committed.
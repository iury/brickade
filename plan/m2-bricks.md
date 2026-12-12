# M2 — Moving & gift bricks

## Scope
1. **Moving bricks `M`** (`src/levels.zig`, `src/game.zig`, `src/render.zig`):
   - New `BrickKind.moving`, ASCII char `M`, 1-hit, normal drops/scoring.
   - Same-row `M` bricks form a group sliding 60 px/s; group bounces off
     side walls and steel bricks (treat steel as group boundary).
   - Groups move as a unit; ball collisions use current positions.
2. **Gift bricks `G`** (`src/levels.zig`, `src/game.zig`, `src/render.zig`):
   - New `BrickKind.gift`, ASCII char `G`, 1-hit, gold visual.
   - Guaranteed capsule drop on break: uniform over the 7 good + gamble
     (8 kinds; fireball included only from M4 onward — gate like M1).
3. Parser: extend char switch + `BrickKind` enum; keep `MAX_*` limits.

## Test criteria (TDD)
- Parser recognizes `M`/`G` and rejects unknown chars as before.
- Moving group slides at 60 px/s, reverses at walls, reverses/blocks at
  steel; bricks stay contiguous within a group.
- Gift break always spawns exactly one capsule, drawn from the 8-kind pool.
- Moving-brick ball collisions behave like standard bricks otherwise.

## SPEC.md updates
- Brick kinds table (`M`, `G`), gift drop pool rule.

## Done when
- `zig build test` green, marked `[x]` in plan/PLAN.md with commit hash,
  SPEC.md updated, committed.
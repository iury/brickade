# M1 — Capsules & ladder paddle

## Scope
1. **Ladder paddle rework** in `src/game.zig`:
   - Replace the current expand/shrink timer logic with a single-slot size
     state machine: shrink 60px / normal 100px / enlarge 160px.
   - Normal untimed; shrink/enlarge run 10s timers decaying to normal.
   - Boss-projectile hit descends one tier (enlarge→normal, normal→shrink
     10s, shrink→stun 1s). Expand climbs (shrink→normal no timer,
     normal→enlarge 10s, enlarge→refresh). Curse-shrink descends
     (enlarge→normal no timer, normal→shrink 10s). Stun doesn't change
     size/timer.
   - Update/replace existing paddle tests (~game.zig:459-462, 943, 1908, 1922).
2. **New capsule kinds** (extend the capsule enum + drop table to 12):
   - Curses (10s each): inverted controls, overdrive (ball +20%),
     paddle-shrink, chaos (random angle nudge per bounce; after paddle
     bounces clamp upward with minimum vertical component; never-fully-
     horizontal guard everywhere).
   - Gamble: instant, uniform from all 12 including itself.
   - Fireball capsule kind exists in the table but its effect lands in M4
     (until then it can behave as a no-op placeholder OR be excluded from
     drops — exclude from drops until M4 to keep M1 testable).
3. **Drop pools**: uniform within pool at per-difficulty rate. **Level 1
   special pool**: good-only minus fireball (expand, slow, laser, sticky,
   multiball, life) — no curses, no gamble.
4. **Rendering**: distinct visuals for the 4 new capsule types + gamble
   (dark-red skull pill for curses, purple "?" pill for gamble) in
   `src/render.zig`; SFX mapping in `src/main.zig`.

## Test criteria (TDD — write failing tests first)
- Ladder transitions: every (current tier × trigger) pair produces the
  locked result; timers cancel-and-restart; expiry → normal; stun rules.
- Curse timers expire and restore prior state; Expand cancels shrink.
- Gamble re-roll can select gamble again; distribution covers full table.
- Chaos: post-paddle-bounce velocity always upward with min vertical
  component (property-style test over many nudges).
- L1 pool contains no curse/gamble/fireball kinds.

## SPEC.md updates
- Paddle model section (ladder), capsule matrix (12 types), L1 drop pool.

## Done when
- `zig build test` green, milestone marked `[x]` in plan/PLAN.md with
  commit hash, SPEC.md updated, committed.
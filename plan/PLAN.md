# BRICKADE Expansion Plan

**Status: complete** — M1–M7 shipped (16 levels, four stacked bosses,
capsules, paddle ladder, medals & persistence). The `plan/` directory is
kept; the SNES port plan (`plan/snes/PLAN.md`) starts from here.

Master checklist. Implement milestones **in order**, sequentially, in the main
session. Each brief in `plan/` is the working memory for that milestone;
SPEC.md is updated as part of each milestone.

## Workflow rules

1. Pick the first unchecked milestone, read its brief, implement via TDD
   (red → green → commit), following the existing test policy (pure-logic
   modules, no raylib imports in logic).
2. When a milestone is done: update SPEC.md, mark it `[x]` below with the
   commit hash, and commit.
3. After M7, do the final task (see below). The `plan/` directory is kept —
   it is no longer auto-deleted.

## Milestones

- [x] **M1 — Capsules & ladder paddle** (`plan/m1-capsules.md`) — 1e2662e
- [x] **M2 — Moving & gift bricks** (`plan/m2-bricks.md`) — 294936a
- [x] **M3 — Bumpers** (`plan/m3-bumpers.md`) — 909beb5
- [x] **M4 — Fireball & music** (`plan/m4-fireball.md`) — c4494e6
- [x] **M5 — Boss rework** (`plan/m5-bosses.md`) — d01b558
- [x] **M6 — Persistence, medals & stage submenu** (`plan/m6-persistence-ui.md`) — eafb626
- [x] **M7 — 16-level content & tuning** (`plan/m7-levels.md`) — 747750b

## Final task

- [x] **Mark the expansion plan complete and commit** (only after M7 is done).
  Keep the `plan/` directory — it is no longer auto-deleted. The SNES port
  plan (`plan/snes/PLAN.md`) starts **only after this plan is complete**.

---

## Locked design decisions (appendix — do not re-litigate)

### Game structure
- 16 levels; bosses at 4, 8, 12, 16. Boss HP **14/21/28** (Easy/Normal/Hard),
  shared by all four bosses. One boss entity, feature-gated per fight.
- Level progression: L1–3 basics (existing L1–L3 retuned: 1-hit, tough,
  steel, explosive) · L4 boss 1 · L5 moving bricks · L6 gift bricks ·
  L7 bumpers + moving/gift mixes · L8 boss 2 · L9–11 hardest mixes ·
  L12 boss 3 · L13–15 gauntlet mixes · L16 boss 4.
- Progressive rows: L1–3 = 3 rows, mid levels 4–5, late levels 6–8
  (within existing `MAX_ROWS = 8`).
- Ball-speed formula retuned so level 16 stays under the 600 px/s cap
  (step 0.08 overshoots; exact numbers finalized in M7).
- Par times computed from brick count + ball speed + expected clear rate,
  with **~15% slack** (medal must not require a perfect run); playtested
  in M7.

### Capsule roster — 12 types
Drop rate per difficulty unchanged (30/20/10%); uniform within the pool.

**Good (7):**
| Capsule | Duration | Effect |
|---|---|---|
| Expand | 10s | Ladder up (see paddle model). |
| Slow | 10s | Ball speed reduced (existing, unchanged). |
| Laser | 10s | Auto-fire every 0.4s; cancels sticky hold. |
| Sticky | 15s | Ball catches on paddle; released on expiry or laser pickup. |
| Multiball | instant | Splits active balls. |
| Life | instant | +1 life. |
| Fireball | 10s | See M4. |

**Bad / curses (4), all 10s, expire on their own:**
| Capsule | Effect |
|---|---|
| Inverted | Paddle input mirrored. |
| Overdrive | Ball speed **+20%**. |
| Paddle-shrink | Ladder down (see paddle model). |
| Chaos | Small random angle nudge on every bounce; after a **paddle** bounce clamp so the ball always travels upward with a minimum vertical component (no near-horizontal/downward exits). Apply a "never fully horizontal" guard on all surfaces. |

**Gamble (1):** instant; uniform random from all 12 **including itself**
(re-roll chains allowed).

**Level 1 special pool:** good-only minus fireball → 6 kinds
(expand, slow, laser, sticky, multiball, life). No curses, no gamble,
no fireball on L1.

**Gift bricks:** guaranteed drop = uniform over the 7 good + gamble (8 kinds).

### Paddle ladder model
- Tiers: **shrink 60px / normal 100px / enlarge 160px**. One active size
  timer at a time (single slot). Normal is untimed; shrink/enlarge run 10s
  timers that decay to normal on expiry.
- **Boss projectile / ram hit** descends one tier: enlarge → normal (cancels
  enlarge timer); normal → shrink (starts 10s timer); **shrink → stun (1s)**,
  shrink timer keeps running.
- **Expand** climbs the ladder: shrink → normal (no timer); normal → enlarge
  (10s timer); enlarge → refresh.
- **Curse-shrink** descends: enlarge → normal (no timer); normal → shrink
  (10s timer).
- Stun doesn't change size or timer.

### New bricks
- **Moving `M`**: 1-hit. Same-row `M` bricks form a group sliding 60 px/s,
  bouncing off walls and steel. Normal drops/scoring.
- **Gift `G`**: 1-hit, gold. Guaranteed capsule drop (see above).
- **Bumper `O`**: static circle, radius ~20. Ball bounces off the circle
  normal with a speed kick `min(speed + 40, cap)`. +25 points, counts toward
  combo, no capsule drops. Glowing ring visual.

### Fireball (M4)
- 10s timed effect. Pierces one non-steel **brick** per hit; against the
  **boss** it deals **2× damage** and the ball bounces normally; against
  **bumpers** the ball always bounces (pierce is brick-only).
- Earned via fireball capsule (uniform drop) **or** reaching 8× combo.
  Re-pickup / re-trigger refreshes the timer. The old 15-brick evolution is
  removed.
- Music pitch-shifted ×~1.25 during the effect, restored on expiry
  (`rl.setMusicPitch`).

### Bosses
- **Stacked design**: bosses are cumulative — boss N has all signature
  mechanics of bosses 1..N-1 plus its own. One entity, feature-gated.
- All bosses keep the baseline (side-to-side movement, phase 2 at ≤50% HP =
  faster + more frequent fire). Boss shots never hit any boss/mini body
  (only paddle and balls). Fireball deals 2× damage, but ghost rolls still
  apply — fireball only doubles *solid* hits.
- **Mixed fire (bosses 2–4)**: deterministic per-fire-tick cycle — phase 1:
  **aimed → −30° → +30°**; phase 2: **aimed → −45° → +45°**. Aimed = at
  the paddle's position at fire time. **No firing while charging or in a
  ghost window.**
- **Charger (bosses 2–4)**: periodic timer — charge every **~12s** (phase 2:
  ~8s), independent of ghost bursts. Telegraph ~0.5s (flash/crouch), locks
  onto paddle x, dives straight down at ~500 px/s through bricks and boss
  bodies. **All hits during the dive are solid** (no ghost rolls). Overlap
  with paddle → ladder penalty (descend a tier, or stun if shrunk). On
  reaching the bottom it vanishes and reappears at the top at random x,
  **stunned 2s**; hits during the stun deal **2× damage**.
- **Reactive ghost (bosses 3–4)**: alternating bursts — next 3 incoming
  hits guaranteed solid (damage lands, can't ghost), then next 3 incoming
  hits each roll 50% ghost (ball passes through, no damage), repeat. A
  pass-through hit puts the boss in a **~0.5s ghost window**: translucent,
  firing suppressed. Solid hits don't suppress fire. Burst state is
  **frozen during a charge** and resumes after; charge always wins over
  ghosting.
- **Boss 1**: baseline only (teaching fight, straight-down fire).
- **Boss 4 — splitter**: pre-split behaves like boss 3 (charges + ghosts).
  At 50% HP splits, +500 phase bonus fires once; split divides the boss's
  *remaining* HP between minis (ceil/floor). Minis: 80×40, top at the boss
  position, bottom 30px below, clamped to world bounds. Both minis move
  **horizontally only** (wall-bounce at boss speed), never collide with
  each other. No further split. Each mini: own independent ghost burst
  (fresh solid-first on spawn), own phase 2 at 50% of **its own** HP
  (faster + more frequent fire); slower downward fire rate while calm.
  **Single active charger**: lower mini first (full charge cycle, same
  ladder penalty); the survivor inherits it when the other dies.

### Medals & persistence (M6)
- Medals tracked **per difficulty** (Easy/Normal/Hard each have their own
  full set): **Speedrun** (clear under par), **Flawless** (no ball lost) ×
  16 levels, + **Champion** (beat final boss) = 33 per difficulty, 99 total.
- Native persistence: JSON at XDG data dir (`~/.local/share/brickade/save.json`).
  Wasm: localStorage via jslib shim (pattern: `web/fullscreen.js` + extern fn).
- Title menu gets a **STAGE** option opening a dedicated stage-select screen:
  8×2 grid + medal pips for the currently-selected difficulty. All stages
  selectable (no unlock gating).

### Build/test
- `zig build run`, `zig build test`; wasm via `zig build -Dtarget=wasm32-emscripten`.
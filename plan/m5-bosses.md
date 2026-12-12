# M5 — Boss rework (stacked design)

## Scope
Refactor the boss in `src/game.zig` into one entity with feature gates,
then implement the four fights. **Bosses stack cumulatively**: boss N has
all signature mechanics of bosses 1..N-1 plus its own. **Boss HP 14/21/28**
(Easy/Normal/Hard), shared by all bosses.

1. **Shared baseline (all bosses)**: side-to-side movement; phase 2 at
   ≤50% HP = faster movement + more frequent fire. Boss shots never hit
   any boss/mini body (only paddle and balls); ladder penalty on paddle
   hit unchanged. Fireball deals 2× damage, but ghost rolls still apply —
   fireball only doubles *solid* hits.
2. **Boss 1**: baseline only (current behavior, retuned to new HP,
   straight-down fire — the teaching fight).
3. **Mixed fire (bosses 2–4)**: deterministic per-fire-tick cycle —
   phase 1: **aimed → −30° → +30°**; phase 2: **aimed → −45° → +45°**.
   Aimed = at the paddle's position at fire time. Phase 2 widens spread.
4. **Charger (bosses 2–4)**: periodic timer — charge every **~12s**
   (phase 2: ~8s), independent of ghost bursts. Telegraph ~0.5s
   (flash/crouch), locks paddle x, dives straight down ~500 px/s through
   bricks and boss bodies. **All hits during the dive are solid** (no
   ghost rolls). No firing while charging. Paddle overlap → ladder
   penalty. Reaches bottom → vanish, reappear at top random x, **stunned
   2s**; hits during stun deal **2× damage**.
5. **Reactive ghost (bosses 3–4)**: burst pattern — next 3 incoming hits
   guaranteed solid, then next 3 each roll 50% ghost (ball passes through,
   no damage), repeat. A pass-through hit puts the boss in a **~0.5s
   ghost window**: translucent, firing suppressed. Solid hits don't
   suppress fire. Burst state is **frozen during a charge** and resumes
   after; charge always wins over ghosting.
6. **Splitter (boss 4)**: pre-split behaves like boss 3 (charges +
   ghosts). At 50% HP splits, +500 phase bonus fires once; remaining HP
   divided ceil/floor between minis. Minis: 80×40, top at the boss
   position, bottom 30px below, clamped to world bounds. Horizontal-only
   movement (wall-bounce at boss speed), never collide with each other,
   no further split. Each mini: own independent ghost burst (fresh
   solid-first on spawn), own phase 2 at 50% of **its own** HP, slower
   downward fire while calm. **Single active charger**: lower mini first,
   full charge cycle; the survivor inherits it when the other dies.
7. Rendering: charger telegraph/stun, ghost translucency, mini sprites,
   new HP bars. SFX in `src/main.zig`.

## Test criteria (TDD)
- HP values per difficulty for all four fights.
- Stacking gates: boss 1 never charges/ghosts/splits; boss 2 never
  ghosts/splits; boss 3 never splits; boss 4 does all.
- Charger: telegraph→dive→reappear sequence; ~12s/~8s phase-2 timer;
  paddle penalty applied; stun window 2× damage; dive hits always solid;
  no fire while charging; ghost burst frozen during charge, resumed after.
- Ghost: burst pattern (3 solid, then 3×50% rolls — seed RNG in tests);
  pass-through deals no damage; pass-through grants ~0.5s non-firing
  ghost window; fireball 2× only on solid hits.
- Splitter: split at 50%, remaining-HP conservation (mini HP sums),
  horizontal-only movement, per-mini phase 2 at own 50%, fresh ghost
  burst per mini, single active charger with inheritance on death,
  +500 bonus once.
- Volley cycle: phase-1 aimed/±30° rotation; phase-2 aimed/±45°;
  aimed shot points at the paddle at fire time.

## SPEC.md updates
- Boss section rewritten: HP table, stacking model, per-boss mechanics,
  firing rules, charge/ghost interaction rules.

## Done when
- `zig build test` green, marked `[x]` in plan/PLAN.md with commit hash,
  SPEC.md updated, committed.
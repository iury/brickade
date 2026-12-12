# M7 — 16-level content & tuning

## Scope
1. **16 levels** (`src/levels.zig`): `LEVEL_COUNT = 16`; bosses at
   4/8/12/16 wired to M5 feature gates.
   - L1–3: existing levels retuned, 3 rows.
   - L4 boss 1 · L5 moving · L6 gift · L7 bumpers + moving/gift mixes ·
     L8 boss 2 · L9–11 hardest mixes · L12 boss 3 · L13–15 gauntlet mixes ·
     L16 boss 4.
   - Progressive rows: L1–3 = 3, mid = 4–5, late = 6–8 (≤ MAX_ROWS 8).
   - L1 drop pool = good-only minus fireball (implemented in M1; verify).
2. **Speed formula retune** (`src/game.zig`): step 0.08 overshoots the 600
   cap at L16 (Normal ≈ 836). Retune (e.g. step ~0.03 → ≈551) so every
   level/difficulty stays under cap; document final formula in SPEC.md.
3. **Par times**: derive per level from brick count + ball speed +
   expected clear rate with **~15% slack**; playtest and adjust. Replace
   the 5-entry `parTimes` with 16 entries.
4. Verify time bonus, medals (M6), and stage grid (M6) against 16 levels.

## Test criteria (TDD)
- All 16 levels parse; brick counts within MAX limits; boss levels have
  correct gate flags.
- Speed formula: max speed across all levels/difficulties < 600.
- Par times: 16 entries; each ≥ computed minimum (sanity test).
- Full playthrough smoke: stage select → L1 → … → L16 selectable/startable.

## SPEC.md updates
- Level table (16 rows: layout summary, par times), final speed formula.

## Done when
- `zig build test` green, marked `[x]` in plan/PLAN.md with commit hash,
  SPEC.md updated, committed.

## Then: final task
- Mark the plan complete, commit. Keep the `plan/` directory (no longer
  auto-deleted). The SNES port plan (`plan/snes/PLAN.md`) starts only after
  this milestone is done.
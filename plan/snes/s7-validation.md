# S7 — Hardware validation & parity

## Scope
1. **Flashcart run**: flash the final ROM; verify boot, save persistence
   across power cycles, and audio on real hardware.
2. **Accuracy pass**: full playthrough on ares; fix timing-sensitive bugs
   snes9x tolerates.
3. **Parity checklist**: walk SPEC.md (as it stands now, incl. the
   post-M7 tuning pass) feature by feature against the SNES build; record
   results in `snes/PARITY.md`.
4. ROM size audit against the ~4 Mbit budget.

## Validation gate
- Playable on the flashcart: title → stage select → L16 + boss, save
  survives a power cycle.
- ares playthrough clean (no crashes, no visual corruption).
- PARITY.md signed off; every SPEC.md feature accounted for.

## Done when
- Committed; marked `[x]` in plan/snes/PLAN.md with the commit hash. SNES
  port plan complete.

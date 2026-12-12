# M6 — Persistence, medals & stage submenu

## Scope
1. **Persistence layer** (new pure-logic module, e.g. `src/save.zig`):
   - Native: JSON at XDG data dir (`~/.local/share/brickade/save.json`).
   - Wasm: localStorage via jslib shim (copy pattern from
     `web/fullscreen.js` + extern fn in `src/main.zig`).
   - Data: per-difficulty medal flags — Speedrun (clear under par) and
     Flawless (no ball lost) for each of 16 levels, + Champion (beat final
     boss). 33 per difficulty, 99 total. Handle missing/corrupt save files.
2. **Medal tracking** (`src/game.zig`): set flags on level clear /
   game-over conditions; persist on change.
3. **Stage submenu UI** (`src/game.zig`, `src/render.zig`, `src/touchui.zig`):
   - Title menu gains a **STAGE** option opening a dedicated stage-select
     screen: 8×2 grid, medal pips for the currently-selected difficulty,
     all stages selectable (no gating). Replaces the current cramped inline
     selector. Mobile-friendly touch targets.
4. High score persistence rides on the same save file.

## Test criteria (TDD)
- Save round-trip (serialize→deserialize) incl. empty/corrupt file cases
  (pure-logic module, no raylib).
- Medal flags set exactly per rules (under-par boundary, ball-lost
  detection, champion on final boss).
- Per-difficulty isolation: Easy medals don't appear on Hard.
- UI state machine: title → stage select → start; difficulty switch swaps
  displayed medal set.

## SPEC.md updates
- Persistence section (file format, wasm shim), medal rules, menu flow.

## Done when
- `zig build test` green (native + wasm build check), marked `[x]` in
  plan/PLAN.md with commit hash, SPEC.md updated, committed.
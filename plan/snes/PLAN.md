# BRICKADE SNES Port Plan

Master checklist for porting BRICKADE to a real SNES ROM (.smc). The
precondition is met — `plan/PLAN.md` (M1–M7 + final task) is complete —
so the parity target is **SPEC.md as it stands now**: 16 levels (12
handcrafted + 4 boss), 4 stacked bosses, 12 capsules, 3 difficulties,
paddle ladder, medals (99), stage select, high scores, persistence.

> **Revision (2026-12-11):** re-synced after M6/M7 landed and the
> post-M7 tuning pass (charger catch-stun, reactive-ghost streak rules,
> victory beat, flat par bands, 0.3 s pitch ramp). Briefs updated to
> match; no milestone re-scoped.
>
> **Revision (2026-12-12):** corrected stale specs — the title menu is
> difficulty → GAME START → STAGE SELECT (START renamed and reordered),
> the SFX roster is 19 `SfxKind`s not 17, and the frozen victory beat /
> `musicSilent` are gone (boss kills ring the clear jingle over the
> ending theme). Briefs, PLAN and SPEC.md updated to match; no milestone
> re-scoped.

Implement milestones **in order**, one at a time, in the main session. Each
brief in `plan/snes/` is the working memory for that milestone.

## Workflow rules

1. Pick the first unchecked milestone, read its brief, implement it, and
   pass its **validation gate** (boots on snes9x + ares; host tests green
   where applicable) before starting the next. No batching, no jumping
   ahead.
2. When a milestone is done: mark it `[x]` below with the commit hash, and
   commit.
3. Gate satisfied: M6 + M7 of `plan/PLAN.md` are checked off (eafb626,
   747750b) — start at S0.

## Milestones

- [ ] **S0 — Scaffold & toolchain gate** (`plan/snes/s0-scaffold.md`)
- [ ] **S1 — PPU & input** (`plan/snes/s1-ppu-input.md`)
- [ ] **S2 — Game logic port (host-tested)** (`plan/snes/s2-logic-port.md`)
- [ ] **S3 — Levels, game loop & state machine** (`plan/snes/s3-levels-loop.md`)
- [ ] **S4 — Pixel art & HUD** (`plan/snes/s4-pixel-art.md`)
- [ ] **S5 — Audio (SPC + SFX)** (`plan/snes/s5-audio.md`)
- [ ] **S6 — Save system (battery SRAM)** (`plan/snes/s6-save.md`)
- [ ] **S7 — Hardware validation & parity** (`plan/snes/s7-validation.md`)

---

## Locked design decisions (appendix — do not re-litigate)

### Target hardware
- Real SNES + flashcart. Plain 65816, **no enhancement chips** (no SA-1,
  DSP-1, or MSU).
- **LoROM + FastROM**, ~4 Mbit budget. Keep code early in the image:
  RAM/IO mirrors only exist in the first 2 MB.
- NTSC only, 256×224 @ 60 Hz. No PAL variant.

### Graphics
- **Mode 2**: one 8bpp (256-color) BG layer for bricks/HUD/title/stage
  select; 128 sprites for paddle, ball, capsules, boss, lasers, effects.
- Pixel-art rework of the smooth aesthetic. Programmatic first pass
  (render current assets at 256×224, quantize to SNES palettes), then the
  user hand-refines.

### Toolchain (verified; re-checked 2026-12-11)
- C: **vbcc65816_r2** (`~/Documents/vbcc/vbcc65816_linux/vbcc/bin/vc`),
  built with `vc +snes-lo`; requires `VBCC` set and `$VBCC/bin` on PATH.
  Smoke test passed: C → LoROM .sfc → boots in snes9x + ares. vbcc does
  **not** compute the header checksum — our build step fills it in.
- Asm: **vasm6502_oldstyle** (bundled with vbcc, vobj-native) for
  hand-written NMI/PPU/DMA/SPC code. Mixed C+asm link path settled
  2026-12-11: **vlink + vasm** (vlink can't read ca65 o65, ld65 can't
  read vbcc vobj — they can't share an image). ca65/ld65 (cc65 V2.18,
  `/usr/bin`) demoted to standalone cross-check only.

### Music & audio
- Six tracks: full SPC arrangements from scratch in **schismtracker** (.it)
  → **smconv** (`~/.local/bin/smconv`) → embedded .spc.
- SPC700 ARAM is 64 KB (~48–56 KB usable): all six tracks cannot be
  resident — DMA-swap the active track's samples between levels/states via
  a custom SPC700 player.
- Fireball music pitch-shift (parity with `rl.setMusicPitch`): playback
  rate scaling in the custom player, eased over 0.3 s in both directions.
- No music silence (parity with `game.trackFor`): the boss theme cuts at
  the moment of death, and the boss-level clear screens play the ending
  theme — every boss kill rings the level-clear jingle over music, exactly
  like the victory screen.
- SFX: pre-generated from `src/audio_synth.zig` at build time → BRR
  samples (all 19 `SfxKind`s).

### Save
- Battery-backed SRAM (flashcart confirmed). Set the SRAM bit in the cart
  header; standard latch enable/disable ($00:8000/$00:8001). Magic +
  checksum; fall back to defaults on fresh/corrupt battery. Persists the
  `src/save.zig` model: format version + one high score + 99 medal flags
  (33 per difficulty). Dirty-only writes — never per frame.

### Parity contract
- SPEC.md as it stands now (post-M7 + post-M7 tuning): 16 levels (12
  handcrafted + 4 boss, `levels.bossFight`), bosses at 4/8/12/16 (HP
  14/21/28) as **stacked fights** (baseline → +mixed fire/charger →
  +reactive ghost → +splitter), 12 capsules, 3 difficulties, paddle
  ladder model, moving/gift/bumper bricks, fireball (capsule or 8×
  combo), medals (99 = 33 × 3 difficulties), stage select (8×2, medal
  pips, no unlock gating), high scores + persistence, early boss kills
  clearing straight into the level-clear screen, pause menu, flat par
  bands (L1–8 = 90 s, L9–15 = 120 s, L16 = 180 s).
- Level data: **generator script** emits `snes/src/levels_data.h` from
  `src/levels.zig` at build time — single source of truth, no drift.

### Testing
- Host: ported C logic runs under gcc against the existing headless tests
  as the parity spec (S2 gate).
- Emulators: snes9x for fast iteration; ares for the accuracy pass (S7).

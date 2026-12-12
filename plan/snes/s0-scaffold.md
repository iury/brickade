# S0 — Scaffold & toolchain gate

## Scope
1. Create the `snes/` directory: source layout (`src/`, `tools/`, `assets/`,
   `audio/`) and a build script (`snes/build.sh`) wiring:
   - vbcc65816 (`~/Documents/vbcc/vbcc65816_linux/vbcc`, `vc +snes-lo`)
     for C.
   - ca65/ld65 for asm.
2. **Wire the mixed link path** (decision made 2026-12-11, recorded at the
   bottom of this file): vlink + vasm6502_oldstyle. One ROM containing
   vbcc-compiled C plus vasm asm; re-run the mixed smoke test (C function +
   asm data in one image) as part of the build script.
3. Cart header (ours, not vbcc's placeholder): title "BRICKADE", LoROM NTSC
   mode, correct ROM/RAM sizes, **SRAM-enable bit**, and the **computed
   checksum** at $FFDC–$FFDF (sum-of-ROM rule).
4. Boot screen: "BRICKADE — S0 OK" text on the BG plus one moving sprite.

## Validation gate
- `snes/build.sh` from clean produces a ROM that boots in **snes9x and
  ares**.
- Checksum verified (no header complaints from the emulators).
- Chosen link path recorded at the bottom of this file.

## Done when
- Committed; marked `[x]` in plan/snes/PLAN.md with the commit hash.

## Link path decision (2026-12-11)

**vlink + vasm6502_oldstyle** is the mixed C+asm path; ca65/ld65 is
cross-check only.

- vlink cannot read ca65 o65 objects ("File format not recognized");
  ld65 cannot read vbcc vobj ("unknown type") — the two toolchains
  cannot share one image.
- vasm6502_oldstyle (bundled with vbcc) emits vobj natively: mixed smoke
  test (C + asm section) linked to one .sfc and booted in snes9x.
- vasm oldstyle syntax gotchas: directives take no dot (`word`, not
  `.word`); section names must match the vlink script (`zp1`, `zp2`,
  `zpage`, `text`, `header`, `vectors`, ...). The `snes-lo` config
  already wires vasm with the right flags
  (`-816 -vobj3 -Fvobj -ldots -opt-branch -nowarn=62`).
- vbcc invocation needs `VBCC` set and `$VBCC/bin` on PATH; the binary
  is `~/Documents/vbcc/vbcc65816_linux/vbcc/bin/vc`.

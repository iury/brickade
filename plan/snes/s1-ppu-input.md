# S1 — PPU & input

## Scope
1. Mode 2 init: BG2 enable, 8bpp tilemap, palette load, correct
   screen-off/on sequencing per the hardware docs.
2. NMI handler: VBlank sync, frame counter, OAM DMA (sprite updates),
   BG dirty-flag redraws.
3. Joypad read: bit-banged $4016/$4017, edge detection, full button set
   (D-pad + 6 buttons + start/select).
4. Proof scene: a tile field plus one controllable sprite (D-pad moves it).

## Validation gate
- Boots in snes9x + ares; no flicker/tearing at VBlank.
- Sprite responds to the D-pad in both emulators; auto-repeat behaves.
- NMI/DMA timing stable (no OAM corruption under fast movement).

## Done when
- Committed; marked `[x]` in plan/snes/PLAN.md with the commit hash.

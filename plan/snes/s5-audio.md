# S5 — Audio (SPC + SFX)

## Scope
1. **SFX**: build-time generation from `src/audio_synth.zig` (host tool
   emits BRR samples + table headers) → embedded in the ROM. Wire all 19
   `SfxKind` sounds (brick hit, steel clank, bumper bounce, paddle bounce,
   wall bounce, laser, capsule catch, curse chime, ball loss, explosion,
   boss hit, level clear, game over, menu blip, boss shot, fireball
   pierce whoosh, boss ghost whoo, boss telegraph hum, boss dive rush).
2. **Music**: arrange the six tracks from scratch in schismtracker (.it) —
   title, three level themes, boss, ending — matching each state/level
   mood; convert with smconv; embed the .spc.
3. Custom SPC700 player: track playback, **per-track sample DMA swapping**
   (ARAM ~48–56 KB budget — active track only), fireball pitch-shift
   (playback rate scaling, eased over 0.3 s both directions), music
   stop/fade on state change.
4. Track mapping mirrors the `src/audio.zig` trackFor/musicPitchFor logic:
   title theme on menu/stage select, level themes rotate `levelIndex % 3`,
   boss theme while the boss is active, ending theme on victory/game over
   and on the boss-level clear screens; every boss kill rings the
   level-clear jingle (the `.victory` event) and the `.levelClear` jingle
   is suppressed on boss levels so it is not doubled.

## Validation gate
- All SFX audible in-game in snes9x; no ARAM overflow (assert in player).
- Each of the six tracks plays on its state/level; transitions clean.
- Boss-level clear screens play the ending theme with the clear jingle.
- Fireball pitch-shift audible and restored on expiry.

## Done when
- Committed; marked `[x]` in plan/snes/PLAN.md with the commit hash.

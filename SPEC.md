# BRICKADE — Design Spec

A full-retro Arkanoid clone built with **Zig 0.17 + raylib (raylib-zig 6.2)**, targeting
native desktop **and** wasm/emscripten. SNES-era vibe: vivid 16-bit palette, smooth
shapes with glow, no pixel crunch. SFX are procedurally generated; music is six
embedded CC0 OGG tracks (see Audio).

## Development policy: TDD

Every milestone follows **red → green → commit**:

1. Write failing tests for the logic first (`zig build test` fails).
2. Implement the minimum code to pass.
3. Commit with a descriptive message.

Pure game logic (physics, level parsing, game state, scoring, power-ups, boss AI,
audio DSP) lives in modules that **do not import raylib**, so tests run headless and
deterministically (seeded RNG). Rendering, input, and audio wiring are thin layers
over that tested core.

## Module layout

| File                | Role                                                        | raylib? |
|---------------------|-------------------------------------------------------------|---------|
| `src/main.zig`      | Window, main loop, game-state flow, input, event → SFX       | yes     |
| `src/render.zig`    | All drawing (SNES palette, HUD, effects)                     | yes     |
| `src/audio.zig`     | raylib audio wiring (Sound from generated Wave, MusicStream) | yes     |
| `src/game.zig`      | Game state, update, scoring, power-ups, boss, events         | no      |
| `src/physics.zig`   | Vectors, rects, ball stepping, collision, reflection         | no      |
| `src/levels.zig`    | ASCII level definitions + parser                             | no      |
| `src/touchui.zig`  | Touch UI: layout rects (single source of truth for render + hit-testing), per-touchpoint tracking, tap/hold resolution | no |
| `src/audio_synth.zig` | Procedural SFX DSP                                         | no      |
| `src/tests.zig`     | Test root (imports all pure modules; `zig build test`)       | no      |

## World & constants

- Window: **800×600**, fixed, non-resizable.
- Paddle: 100×14 px, y=560, speed **550 px/s**. Expanded: 160 px wide.
- Ball: radius 7. Launch angle **75° above horizontal**, fired in the last
  paddle movement direction (a fresh game serves to the right).
  After any wall/brick bounce the trajectory is kept at least **30° from
  horizontal** (speed preserved), so the ball can never ping-pong flat.
- Bricks: 50×24 px grid, 15 columns (750 px wide, 25 px margins), first row y=90,
  row pitch 28 px.
- Capsules: fall at **150 px/s**, caught by paddle.
- Ball speed cap: **600 px/s**. Speed-up: **+8% per 10 bricks destroyed** (capped).
  Per-level base speed: `difficulty.base × (1 + 0.08 × (level − 1))`.

## Difficulties (selected on the title screen; see Input for per-device controls)

|            | Lives | Base ball speed | Boss HP | Capsule drop |
|------------|-------|-----------------|---------|--------------|
| Easy       | 5     | 300 px/s        | 20      | 30%          |
| Normal     | 3     | 380 px/s        | 30      | 20%          |
| Hard       | 1     | 450 px/s        | 40      | 10%          |

## Levels

5 levels total: **4 handcrafted ASCII levels + final boss level**.
ASCII chars: `.` empty, `X` 1-hit, `Y` 2-hit, `S` steel (indestructible), `E` explosive.
Progression: level 1 teaches basics; 2 introduces tough+steel; 3 explosive; 4 mixed
gauntlet; 5 boss.

Par times for the time bonus: **60 / 75 / 90 / 105 / 120 s** (levels 1–5).
Timer runs only during active play (frozen while paused).

## Bricks & scoring

| Brick     | Behavior                                        | Points |
|-----------|-------------------------------------------------|--------|
| 1-hit     | destroyed in one hit                            | 50     |
| 2-hit     | cracks (color change) then destroyed            | 100    |
| Steel     | indestructible, ball bounces                    | 0      |
| Explosive | destroys all 8 neighbors (non-steel), chains    | 150    |

- **Combo**: multiplier grows per brick destroyed without paddle contact
  (`min(8, consecutive)`), resets on paddle hit. Explosions count each brick.
- Level clear: **+1000**. Time bonus: `max(0, floor(par − elapsed)) × 20`.
- A level clears when every **destructible** brick is gone; indestructible
  steel never counts toward the clear check.
- Boss hit: **+100**. Phase bonus at 50% HP: **+500**. Boss defeat: **+5000**.
- High score: **session-only** (no persistence), shown on title / game over / victory.

## Power-ups (capsules)

Drop: **per-difficulty chance per destroyed brick** (never steel, never from
explosions) and **the same chance per boss hit**: Easy 30%, Normal 20%, Hard 10%.
Random kind. Temporary effects last **10 s** (Sticky: **15 s**), re-collect
**refreshes** (no stacking).

| Capsule | Effect |
|---------|--------|
| Expand  | paddle 160 px wide (10 s); cancels the boss-shot shrink/stun |
| Slow    | ball moves at 60% speed (10 s) |
| Laser   | autofire: a shot every 0.4 s while active (10 s), no button needed; shots hit with their full 6 px width; picking it up releases any held ball |
| Sticky  | one ball catches on the paddle for 15 s, then releases automatically |
| Multiball | splits into 3 (max 6 balls alive); new balls always move upward |
| Life    | +1 life |

**Interaction matrix:**
1. Laser ⇄ Sticky are mutually exclusive: picking one up cancels the other;
   picking up Laser also releases any held ball.
2. Expand & Slow are independent; both can be active.
3. Sticky lasts 15 s. When it expires, every held ball is released
   automatically.
4. One hold slot: with a ball already held, extra balls bounce off the paddle
   normally.
5. Every release (button press, Sticky expiry, Laser pickup) fires the ball in
   the last paddle movement direction; a fresh game serves to the right.
6. On losing the last ball: all effects end, paddle resets, new ball spawns stuck.
7. Extra life: instant, no interaction.
8. Capsules can drop while any effect is active.

## Boss (level 5)

- 160×60 enemy at the top, moves side-to-side, bounces off walls (80 px/s).
- Ball contact: −1 HP, **0.3 s cooldown** between hits, ball reflects.
- Fires projectiles downward every 2.2 s. **Phase 2** below 50% HP: 140 px/s,
  fires every 1.0 s.
- Projectile hits ball: projectile destroyed, ball velocity **reflected** (same
  speed), 0.5 s white stun-flash. Ball is never destroyed by projectiles.
- Projectile hits **paddle**: paddle shrinks to 60 px for 10 s; a further hit
  while shrunk stuns the paddle (immobile) for 1 s instead. Catching Expand
  cancels both penalties immediately.
- Boss HP by difficulty (see table). Defeat → victory screen.

## Input

Keyboard:
- ←/→ or A/D: move paddle; on title change the active row's option (clamped)
- ↑/↓ or W/S: on title switch between the DIFFICULTY and STAGE rows (wrap)
- Space, X, **or Enter**: launch ball / release sticky; confirm on menus
- P or Esc: pause

Gamepad (first connected; analog deadzone 0.2, d-pad = full speed):
- Left stick / d-pad ←→: move paddle; on title change the active row's option
- D-pad ↑/↓: on title switch between the DIFFICULTY and STAGE rows
- **Any of the four face buttons**: contextual action (launch / release)
- Start: pause. Any button on title: confirm.

Touch (mobile; the touch UI appears once touch input is seen):
- **Hold ◀ / ▶** tiles (bottom corners, playing only): move the paddle; both
  held = stop. Sliding off a tile releases it.
- Title: tap a difficulty or stage tile to select it directly; the wide
  **START** button begins the run (dead space does nothing).
- Pause: tap **CONTINUE** / **QUIT** buttons (dead space does nothing).
- **Tap anywhere off the buttons**: launch ball / release sticky while
  playing; confirm on level-clear / game-over / victory screens.
- ⏸ button: pause toggle. ⛶ button (wasm builds): fullscreen toggle.
- A tap is a quick release (≤0.35 s, ≤50 px travel) on free space; touches
  on movement tiles and buttons never double-fire as taps. Multi-touch is
  supported: one thumb can hold a movement tile while another taps to launch.
- main.zig feeds the tracker **every frame, including frames with no
  touches**: a slot is freed only on an observed release, and browsers reuse
  touch ids, so a skipped empty frame would make the next tap look like the
  same finger still held and never fire.

## Game states

`Title (stage + difficulty select + high score) → Playing → LevelClear (tally: clear
points + time bonus) → next level … → Victory | GameOver → Title`. Pause overlays
Playing with a CONTINUE / QUIT menu (up/down selects, action confirms, the pause
key always resumes; on touch, tap the CONTINUE / QUIT buttons); QUIT returns to
the title and commits the session high
score. Starting from the title begins a fresh run (score 0, full lives for the
difficulty) at the selected stage; the stage pick persists across title visits.
On game over the paddle is not drawn (the ball-loss explosion takes its place);
on victory the boss is not drawn (the defeat explosion takes its place).

## Audio (procedural SFX, embedded music)

- **SFX** (generated into `Sound`): brick hit, steel clank, paddle bounce, wall
  bounce, laser, capsule catch, ball loss, explosion, boss hit,
  level clear, game over, victory, menu blip (title option changes), boss shot.
- **Music**: CC0 OGG tracks by Juhani Junkala (`src/music/`, see its
  CREDITS.txt), embedded at compile time (`@embedFile`) and decoded by raylib
  from memory via `MusicStream` (seamless internal looping). `game.trackFor`
  picks the track: title theme on the menu, three level themes rotating across
  the brick levels, the boss theme while the boss is active, the ending theme
  on victory or game over. Music plays at half volume under the SFX, and
  pausing the game pauses the music (resuming restores it mid-track).
- `game.zig` emits an **event stream** (brick destroyed, ball lost, etc.); `main.zig`
  maps events to sounds. Logic stays audio-free.

## Rendering (SNES vibe, no sprites)

- Deep space-blue/purple gradient background with static starfield.
- Vivid saturated brick colors; 2-hit bricks show a crack state; steel = gray sheen;
  explosive = orange with pulse.
- Glowing ball with short motion trail; gradient paddle with edge caps.
- Bricks render as individual rounded tiles inset 1 px per side, so same-row
  neighbors never blend into a band; two-tone shading keeps the depth.
- HUD: score, high score, lives (ball icons), level, active power-up timers.
- Capsules: rounded colored pills with a letter glyph.

## Build

- `zig build run` — native (uses `$DISPLAY`).
- `zig build -Dtarget=wasm32-emscripten && zig build run -Dtarget=wasm32-emscripten` — web.
- `zig build test` — headless unit tests (pure modules only).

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
| `src/save.zig`      | Persistence data model + JSON codec (medals, high score)     | no      |
| `src/touchui.zig`  | Touch UI: layout rects (single source of truth for render + hit-testing), per-touchpoint tracking, tap/hold resolution | no |
| `src/audio_synth.zig` | Procedural SFX DSP                                         | no      |
| `src/tests.zig`     | Test root (imports all pure modules; `zig build test`)       | no      |

## World & constants

- Window: **800×600**, fixed, non-resizable.
- Paddle: 100×14 px, y=560, speed **550 px/s**. Size tiers (ladder model):
  shrink **60 px** / normal **100 px** / enlarge **160 px** (see Power-ups).
- Ball: radius 7. Launch angle **75° above horizontal**, fired in the last
  paddle movement direction (a fresh game serves to the right).
  After any wall/brick bounce the trajectory is kept at least **30° from
  horizontal** (speed preserved), so the ball can never ping-pong flat.
- Bricks: 50×24 px grid, 15 columns (750 px wide, 25 px margins), first row y=90,
  row pitch 28 px.
- Capsules: fall at **150 px/s**, caught by paddle.
- Ball speed: base **450 px/s** for every difficulty and level; cap **600 px/s**.
  Rally acceleration: every paddle hit adds **+10 px/s** (capped); a fresh
  serve always launches at base speed, so the rally resets when the ball is
  lost. Bumper kicks add +30 px/s (see Bricks & scoring).

## Difficulties (selected on the title screen; see Input for per-device controls)

|            | Lives | Boss HP | Capsule drop |
|------------|-------|---------|--------------|
| Easy       | 5     | 14      | 33%          |
| Normal     | 3     | 21      | 25%          |
| Hard       | 1     | 28      | 15%          |

## Levels

**16 levels**: 12 handcrafted ASCII levels + 4 boss levels.
ASCII chars: `.` empty, `X` 1-hit, `Y` 2-hit, `S` steel (indestructible), `E` explosive,
`M` moving (slides in same-row groups), `G` gift (guaranteed capsule drop),
`O` bumper (indestructible bouncer).

| Lvl | Content | Rows | Par (s) |
|-----|---------|------|---------|
| 1 | basics: 1-hit bricks | 3 | 90 |
| 2 | tough + steel | 3 | 90 |
| 3 | explosive | 3 | 90 |
| 4 | **boss 1** (baseline) | — | 90 |
| 5 | moving bricks: wide sliding runs | 4 | 90 |
| 6 | gift bricks under a tough wall | 4 | 90 |
| 7 | bumpers + moving/gift mixes | 5 | 90 |
| 8 | **boss 2** (+ mixed fire, charger) | — | 90 |
| 9 | hardest mix: steel-anchored movers, gifts, bumpers, explosive seams | 6 | 120 |
| 10 | hardest mix: chasing mover groups, steel lattice, full L3 wall | 7 | 120 |
| 11 | hardest mix: 8-row wall — movers, full gift/tough rows, steel anchors | 8 | 120 |
| 12 | **boss 3** (+ reactive ghost) | — | 120 |
| 13 | gauntlet: movers caged in steel, bumper pinball row | 7 | 120 |
| 14 | gauntlet: mover groups, steel/tough lattice, lone movers | 8 | 120 |
| 15 | gauntlet: pre-final wall — movers, full gift row, tough gaps | 8 | 120 |
| 16 | **boss 4** (+ splitter) | — | 180 |

Progression rules: L1–3 teach the roster (3 rows each); mid levels (5–7) run
4–5 rows; late levels (9–15) run 6–8 rows — always within the 8-row grid.
The 16-level count feeds the stage-select grid (8×2, no unlock gating), the
medal slots (16 per difficulty) and the music rotation (`levelIndex % 3`
across the three level themes; boss levels play the boss theme).

**Par times** (time bonus + Speedrun medal): flat hand-tuned bands —
L1–8 = 90 s, L9–15 = 120 s, L16 = 180 s. A test enforces that every par
covers the hit-count estimator's floor (`hits × 420 px ÷ 450 px/s
× 1.15` slack — tough ×2, explosive ×0.8 chaining,
steel/bumpers free), so the bands always sit above a clean estimated
clear. Timer runs only during active play (frozen while paused).

## Bricks & scoring

| Brick     | Behavior                                        | Points |
|-----------|-------------------------------------------------|--------|
| 1-hit     | destroyed in one hit                            | 50     |
| 2-hit     | cracks (color change) then destroyed            | 100    |
| Steel     | indestructible, ball bounces                    | 0      |
| Explosive | destroys all 8 neighbors (non-steel), chains    | 150    |
| Moving    | 1-hit; same-row groups slide at **60 px/s**, bouncing off the side walls and any other brick in the row (steel is the canonical boundary); groups stay contiguous | 50     |
| Gift      | 1-hit, gold; **guaranteed capsule drop** on break (see drop pools) | 50     |
| Bumper    | indestructible static circle (radius 20, cell-centered); ball reflects off the circle normal with a speed kick `min(speed + 30, cap)`; never destroyed, never drops capsules; lasers are absorbed; explosions spare it; moving groups bounce off it | 25 × combo |

- **Combo**: multiplier grows per brick destroyed without paddle contact
  (`min(8, consecutive)`), resets on paddle hit. Explosions count each brick.
  Bumper bounces count toward the combo too.
- Level clear: **+1000**. Time bonus: `max(0, floor(par − elapsed)) × 20`.
- A level clears when every **destructible** brick is gone; indestructible
  steel and bumpers never count toward the clear check.
- Boss hit: **+100**. Phase bonus at 50% HP: **+500**. Boss defeat: **+5000**.
- High score: **persisted** across sessions (see Persistence & medals),
  shown on title / game over / victory.

## Power-ups (capsules)

Drop: **per-difficulty chance per destroyed brick** (never steel, never
bumpers — they are never destroyed — never from explosions) and **the same
chance per boss hit**: Easy 33%, Normal 25%, Hard 15%.
The kind is uniform random within the level's drop pool. Temporary effects last
**10 s** (Sticky: **15 s**, Fireball: **5 s**), re-collect **refreshes** (no
stacking).

**Drop pools** (uniform within a pool):

- **Level 1**: good-only minus fireball — Expand, Slow, Laser, Sticky,
  Multiball, Life. No curses, no gamble, no fireball.
- **Every other level**: the seven good kinds (fireball included),
  all four curses, and Gamble.
- **Gift bricks**: a guaranteed drop on every break, uniform over the good
  kinds (fireball included) plus Gamble. No curses, and the random
  per-brick roll does not apply on top. Like every other drop it is subject to
  the on-screen capsule cap (16): at the cap a broken gift spawns nothing.

**Paddle ladder** — one size-timer slot at a time. Normal is untimed; shrink
and enlarge run **10 s** timers that decay to normal on expiry.

- A **boss projectile hit descends** one tier: enlarge → normal (timer
  cancelled); normal → shrink (10 s timer); shrink → **stun** (1 s), the
  shrink timer keeps running.
- **Expand climbs**: shrink → normal (no timer); normal → enlarge (10 s
  timer); enlarge → refresh. It also clears any stun immediately.
- The **paddle-shrink curse descends**: enlarge → normal (no timer);
  normal or shrink → shrink with the timer cancelled and restarted. No stun.
- Stun changes neither size nor timer.

| Capsule  | Type   | Effect |
|----------|--------|--------|
| Expand   | good   | climbs the paddle ladder one tier (see above) |
| Slow     | good   | ball moves at 80% speed (10 s) |
| Laser    | good   | autofire: a shot every 0.4 s while active (10 s), no button needed; shots hit with their full 6 px width; picking it up releases any held ball |
| Sticky   | good   | one ball catches on the paddle for 15 s, then releases automatically at base speed (the rally resets) |
| Multiball| good   | splits into 3 (max 6 balls alive); new balls always move upward |
| Life     | good   | +1 life |
| Fireball | good   | the ball pierces non-steel bricks for 5 s: each one is destroyed (tough in a single hit) and the ball flies straight through; steel and bumpers still bounce, the boss takes **double damage** but still bounces; re-pickup refreshes the timer; also earned free by reaching an 8× combo (once per reaching — the combo must drop and climb back to the cap to fire again); the music pitch rises ×1.25 while active |
| Inverted | curse  | paddle input mirrored (10 s) |
| Overdrive| curse  | ball speed **+25%** (10 s); composes multiplicatively with Slow |
| Paddle-shrink | curse | descends the paddle ladder one tier (see above) |
| Chaos    | curse  | every bounce gets a small random angle nudge (±12°); after a **paddle** bounce the ball is clamped to always travel upward with at least half the speed as vertical component; the never-fully-horizontal guard is re-applied on all surfaces |
| Gamble   | gamble | instant: applies a uniform random effect from all 12 kinds **including itself** (re-roll chains allowed) |

Curses expire on their own after 10 s and restore normal play (paddle-shrink
is the exception: it moves the ladder, and that tier's own timer then decays
to normal or an Expand lifts it).

**Interaction matrix:**
1. Laser ⇄ Sticky are mutually exclusive: picking one up cancels the other;
   picking up Laser also releases any held ball.
2. Expand & Slow are independent; both can be active. Curses are independent
   of each other and of good effects; Overdrive and Slow compose.
3. Sticky lasts 15 s. When it expires, every held ball is released
   automatically.
4. One hold slot: with a ball already held, extra balls bounce off the paddle
   normally.
5. Every release (button press, Sticky expiry, Laser pickup) fires the ball in
   the last paddle movement direction; a fresh game serves to the right.
6. On losing the last ball: all effects end, the paddle resets to the normal
   tier, new ball spawns stuck.
7. Extra life: instant, no interaction.
8. Capsules can drop while any effect is active.
9. A ball lost on the frame the level ends anyway (the boss dies, or the last
   brick clears) is forgiven: the loss still kills Flawless, but a fatal loss
   spends no life and ends no run.

## Bosses (levels 4, 8, 12, 16) — stacked fights

Four boss fights share one HP pool per difficulty: **14 / 21 / 28**
(Easy / Normal / Hard). The fights **stack cumulatively**: boss N has every
signature mechanic of bosses 1..N-1 plus its own. **Levels 4, 8, 12 and 16
run fights 1, 2, 3 and 4** (`levels.bossFight`). Every boss down rings the
level-clear jingle at the moment of death over the ending theme; an early
boss then shows the level-clear screen (time bonus + medals apply), which
advances to the next fight; beating boss 4 wins the game straight away.

| Fight | Mechanics |
|-------|-----------|
| 1     | Baseline only — the teaching fight |
| 2     | + mixed fire, + the charger |
| 3     | + the reactive ghost |
| 4     | + the splitter |

**Baseline (all fights).** 160×60 body at the top, moves side-to-side and
bounces off walls (80 px/s). Ball contact: −1 HP, **0.3 s cooldown** between
hits, ball reflects — the body is a **plain brick for ball velocity**: the
reflection mirrors the ball's own velocity off the surface normal and
preserves its speed, whatever the body is doing. A body can push the ball but
never slow it down, and every body state is time-bounded, so a body that
catches a slowed ball only nudges it for a bounded time. **Phase 2** at ≤ 50% HP: 140
px/s, faster fire. Boss
shots never hit the boss or mini bodies. Projectile hits ball: projectile
destroyed, ball velocity **reflected** (same speed), 0.5 s white stun-flash;
the ball is never destroyed by projectiles. Projectile hits **paddle**:
descends the paddle ladder one tier; a hit on an already-shrunk paddle stuns
it (immobile) for 1 s instead. Catching Expand clears the stun immediately.

**Mixed fire (fights 2–4).** Every fire tick cycles deterministically:
phase 1 fires aimed → −30° → +30°, phase 2 fires aimed → −45° → +45°. Aimed
shots point at the paddle's position **at fire time**; all shots keep the
projectile speed. No firing while charging or while ghosted.

**Charger (fights 2–4).** The boss charges after an idle wait of **8–12 s**
(**6–9 s** in phase 2), rolled fresh after every cycle — the fight's first
charge included. The cycle is: a ~0.5 s telegraph — the
body **holds its position** and flashes — then it dives at ~500 px/s toward
the **paddle's position at dive start**: a straight line, diagonals allowed,
the total speed kept at 500 px/s, **through bricks and boss bodies**; the side
walls no longer clip the dive, so a diagonal line may slide off-screen (a
missed dive re-enters at a fresh x; a caught body is walked back in by
patrol). All hits during telegraph
and dive are solid (the charge wins over ghosting). Paddle overlap applies
the ladder penalty once per dive. A dive ends two ways. **Catching the
ball** — a solid contact while the body is entirely above the paddle row —
ends it on the spot: the body is **stunned in place for 2 s**, then flies
back up its own lane at 250 px/s and resumes patrol; no vanish. At or below
the paddle row a catch never stuns — the dive simply runs out. **Missing
the ball:** the body sinks until it and its trail are fully off-screen,
then re-enters from above the top of the screen at a random x and walks
down to its patrol row at 250 px/s — no stun; the caught-in-flight stun is
the only one: immobile, silent, and taking **2× damage** (which stacks
with the fireball's 2×). A body travelling its lane (returning, either
direction) is hittable at 1× and silent. The fight-4 charger mini follows
the same rules (8–12 s rolls).

**Reactive ghost (fights 3–4).** Every hit rolls **1/3** to phase through —
but only after **2 s without a solid hit** (every solid hit re-arms the
beat) and **at most 2 ghosts in a row** (any other contact, solid or
blocked, breaks the run). A pass-through deals no damage and ghosts the
body **for as long as a ball is inside it**: translucent, no firing, and
the ball and lasers pass straight through without bouncing. He is solid
again the moment the ball is out — and a charge always wins: telegraph and
dive hits stay solid.

**Splitter (fight 4).** At 50% HP the boss splits (one-time **+500** bonus)
into two 80×40 minis: the remaining HP is split ceil/floor between them, the
upper mini takes the boss position, the lower one sits 30 px below, both
clamped to the world. Minis move **horizontally only**, wall-bouncing at boss
speed, and never collide with each other. Each mini rolls its own ghost
chance (fresh streak and beat), its own phase 2 at 50% of **its own** HP (faster, calmer fire:
3.0 s → 1.6 s straight-down shots), and drops capsules like the boss. Exactly
one mini carries the charger role (the lower one at the split); the survivor
inherits it when its holder dies. A defeated mini bursts where it stood
(explosion + particles) instead of vanishing. Defeating both minis wins the
game.

**Fireball.** Deals 2× damage only on **solid** hits — a ghost roll still
passes through for nothing.

## Persistence & medals

- **Save data**: one JSON document — format version, high score, and the
  medal flags per difficulty.
  - **Native**: `$XDG_DATA_HOME/brickade/save.json`, falling back to
    `~/.local/share/brickade/save.json`; the directory is created on first
    write. Writes go through a temp file + rename, so a crash never leaves
    a half-written save.
  - **Wasm**: localStorage under the `brickade-save` key, via a jslib shim
    (`bd_save_load` / `bd_save_store` in `web/fullscreen.js`, the same
    `--js-library` as the fullscreen button).
  - Missing or corrupt data degrades to a fresh default save — persistence
    never bricks the game. Writes are best effort and happen only when the
    save is dirty (a medal was earned, the high score was banked), never
    per frame.
- **Medals**, tracked **per difficulty** (Easy / Normal / Hard each keep
  their own full set):
  - **Speedrun** — clear a level under par. The boundary matches the time
    bonus: clearing exactly at par does not count.
  - **Flawless** — clear a level without losing a ball.
  - **Champion** — beat the final boss.
  - One Speedrun + Flawless per level (16 levels) plus Champion:
    **33 per difficulty, 99 total**. Flags only ever turn on.
- The stage-select screen shows medal pips for the **currently selected
  difficulty** (switching difficulty on the title swaps the set):
  gold = Speedrun, blue = Flawless on every tile; pink = Champion on the
  final stage tile. Unearned medals render as faint rings.

## Input

Keyboard:
- ←/→ or A/D: move paddle; on the title's DIFFICULTY row change the option;
  on the stage-select screen move the grid cursor
- ↑/↓ or W/S: on title walk the menu rows (DIFFICULTY → GAME START →
  STAGE SELECT, wrap); on the stage-select screen jump a grid row (±8)
- Holding a direction on the title / stage-select screens repeats the step
  after a short delay, then at a fixed rate (keyboard auto-repeat feel)
- Space, X, **or Enter**: launch ball / release sticky; on title confirm the
  row (GAME START begins the run, STAGE SELECT opens the stage-select
  screen); on stage select start at the cursor
- P or Esc: pause; on the stage-select screen Esc returns to the title; on
  the title Esc quits (desktop only — a no-op on web)

Gamepad (first connected; analog deadzone 0.2, d-pad = full speed):
- Left stick / d-pad ←→: move paddle; on the title / stage select change the
  active option / grid cursor
- D-pad ↑/↓: on title switch menu rows; on stage select move the cursor
- **Any of the four face buttons**: contextual action (launch / release /
  menu confirm)
- Start: pause. Any button on title: confirm.

Touch (mobile; the touch UI appears once touch input is seen):
- **Hold ◀ / ▶** tiles (bottom corners, playing only): move the paddle; both
  held = stop. Sliding off a tile releases it.
- Title: tap a difficulty tile to select it directly; **GAME START** begins
  the run at the selected stage; **STAGE SELECT** opens the stage-select
  screen (dead space does nothing).
- Stage select: tap a stage tile to start right there (every stage is
  selectable — no unlock gating); **BACK** returns to the title.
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

`Title (difficulty + GAME START / STAGE SELECT + high score) → [StageSelect (stage
grid with medal pips) →] Playing → LevelClear (tally: clear points + time
bonus; boss levels reach it on the kill) → next level … → Victory | GameOver
→ Title`. Pause overlays
Playing with a CONTINUE / QUIT menu (up/down selects, action confirms, the pause
key always resumes; on touch, tap the CONTINUE / QUIT buttons); QUIT returns to
the title and banks the score into the save. Starting from the title (or from
the stage-select screen) begins a fresh run (score 0, full lives for the
difficulty) at the selected stage; the stage pick persists across title visits
and the stage-select cursor opens on it.
On game over the paddle is not drawn (the ball-loss explosion takes its place);
on victory the boss is not drawn (the defeat explosion takes its place).

## Audio (procedural SFX, embedded music)

- **SFX** (generated into `Sound`): brick hit, steel clank, bumper bounce,
  paddle bounce, wall bounce, laser, capsule catch, curse chime (descending),
  ball loss, explosion, boss hit, level clear, game over, menu blip (title
  option changes), boss shot, fireball pierce whoosh, boss ghost whoo, boss
  telegraph hum, and a sustained boss dive rush (played while the body dives,
  faded to mute when it ends).
- **Music**: CC0 OGG tracks by Juhani Junkala (`src/music/`, see its
  CREDITS.txt), embedded at compile time (`@embedFile`) and decoded by raylib
  from memory via `MusicStream` (seamless internal looping). `game.trackFor`
  picks the track: title theme on the menu, three level themes rotating across
  the brick levels (`levelIndex % 3`), the boss theme while the boss is active,
  the ending theme on victory, game over, and the boss-level clear screens.
  Music plays at half volume under the SFX, and pausing the game pauses the
  music (resuming restores it mid-track). The next level's theme starts fresh
  when the level begins. While the fireball is active the music plays at
  **×1.25 pitch**
  (`game.musicPitchFor`), restored to ×1.0 on expiry or when the effect ends;
  both directions ease over 0.3 s (`audio.setPitch` ramps toward the target
  instead of snapping). The pitch is re-applied after any track change.
- `game.zig` emits an **event stream** (brick destroyed, ball lost, etc.); `main.zig`
  maps events to sounds. Logic stays audio-free. Every boss kill rings the
  level-clear jingle (the `.victory` event) under the explosion; the
  `.levelClear` jingle is suppressed on boss levels so it is not doubled.

## Rendering (SNES vibe, no sprites)

- Deep space-blue/purple gradient background with static starfield.
- Vivid saturated brick colors; 2-hit bricks show a crack state; steel = gray sheen;
  explosive = orange with pulse.
- Glowing ball with short motion trail; gradient paddle with edge caps. While
  the fireball is active the trail burns orange and the glow swells.
- Bricks render as individual rounded tiles inset 1 px per side, so same-row
  neighbors never blend into a band; two-tone shading keeps the depth.
- HUD: score, high score, lives (ball icons), level, active power-up timers.
- Capsules: rounded colored pills — good kinds carry a letter glyph, curses
  are dark skull pills, gamble is a purple "?" pill.

## Build

- `zig build run` — native (uses `$DISPLAY`).
- `zig build -Dtarget=wasm32-emscripten && zig build run -Dtarget=wasm32-emscripten` — web.
- `zig build test` — headless unit tests (pure modules only).

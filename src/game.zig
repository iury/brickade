//! Pure game logic: state machine, scoring, power-ups, boss, events.
//! No raylib imports — fully unit-testable. See SPEC.md.

const std = @import("std");
const physics = @import("physics.zig");
const levels = @import("levels.zig");
const save_mod = @import("save.zig");

pub const Save = save_mod.Save;

pub const Vec2 = physics.Vec2;
pub const Rect = physics.Rect;
pub const BrickKind = levels.BrickKind;

// ---------------------------------------------------------------- constants

pub const WorldW: f32 = 800;
pub const WorldH: f32 = 600;

pub const PaddleW: f32 = 100;
pub const PaddleWExpanded: f32 = 160;
pub const PaddleWShrunk: f32 = 60;
pub const PaddleH: f32 = 14;
pub const PaddleY: f32 = 560;
pub const PaddleSpeed: f32 = 550;

pub const BallRadius: f32 = 7;
pub const BallSpeedCap: f32 = 600;
/// The launch/base ball speed: every difficulty and level starts here. The
/// ball climbs from it via paddle hits and bumper kicks (both capped at
/// BallSpeedCap); overdrive/slow scale travel on top of the stored speed.
pub const BaseBallSpeed: f32 = 450;
pub const MaxBalls: usize = 6;

pub const CapsuleSpeed: f32 = 150;
pub const MaxCapsules: usize = 16;

pub const LaserSpeed: f32 = 600;
pub const LaserCooldown: f32 = 0.4;
pub const MaxLasers: usize = 8;
/// Half the bolt's drawn width: a laser hits a target when this span around
/// its center overlaps the target rect, matching what the player sees.
pub const LaserHalfWidth: f32 = 3;

pub const ProjectileSpeed: f32 = 220;
pub const ProjectileRadius: f32 = 5;
pub const MaxProjectiles: usize = 16;

pub const EffectDuration: f32 = 10;
/// The fireball's pierce window is shorter than the standard effect
/// duration — a burst, not a staple.
pub const FireballDuration: f32 = 5;
/// Sticky is timed like the other power-ups, but longer: one ball may be
/// held for this long, then it is released automatically.
pub const StickyDuration: f32 = 15;
/// How long a timed paddle tier (shrink or enlarge) lasts before decaying
/// to normal. One timer slot is shared by both tiers.
pub const PaddleTierDuration: f32 = 10;
pub const PaddleStunTime: f32 = 1.0;
/// Overdrive curse: ball speed multiplier while active.
pub const OverdriveFactor: f32 = 1.25;
/// Music pitch multiplier while the fireball is active (applied via the
/// audio layer's pitch hook; 1.0 = untouched).
pub const FireballMusicPitch: f32 = 1.25;
/// Chaos curse: maximum random angle nudge (degrees) applied to the ball
/// on every bounce.
pub const ChaosNudgeMaxDeg: f32 = 12;
pub const BallStunTime: f32 = 0.5;
pub const BossHitCooldown: f32 = 0.3;
pub const BossSize = Rect.init(0, 0, 160, 60);
pub const BossY: f32 = 60;
pub const BossSpeed: f32 = 80;
pub const BossSpeedPhase2: f32 = 140;
pub const BossFireInterval: f32 = 2.2;
pub const BossFireIntervalPhase2: f32 = 1.0;

// --- M5 boss rework (stacked design) -------------------------------------
/// Charger: a boss holds position, flashes, then dives. The idle wait before
/// a telegraph is re-rolled after every charge cycle, the first included:
/// 8-12s (phase 2: 6-9s).
pub const BossChargeMin: f32 = 8.0;
pub const BossChargeMax: f32 = 12.0;
pub const BossChargeMinPhase2: f32 = 6.0;
pub const BossChargeMaxPhase2: f32 = 9.0;
/// Lane travel at this speed: up after a catch stun, and down after a
/// missed dive's off-screen re-entry (the body walks back to its lane).
pub const BossReturnSpeed: f32 = 250;
/// The dive trail's length — also how far past the floor a missed dive
/// sinks before the body vanishes, so body and trail leave the screen
/// together.
pub const ChargeTrailLen: f32 = 160;
/// Telegraph before a dive: the body holds its position and flashes. All
/// hits during telegraph and dive are solid (charge wins).
pub const BossChargeTelegraph: f32 = 0.5;
/// Dive speed toward the paddle position locked at dive start: the direction
/// is normalised to this total speed (diagonals allowed), and the body may
/// slide off the side walls mid-dive instead of being clipped to the world.
pub const BossDiveSpeed: f32 = 500.0;
/// After a caught dive the boss is stunned in place: it cannot move or
/// fire, and hits during the stun deal 2x damage.
pub const BossStunTime: f32 = 2.0;
/// Ghost frequency: every hit on a ghost-capable body rolls this chance to
/// phase through — gated by the streak cap and the beat below.
pub const GhostChance: f32 = 1.0 / 3.0;
/// At most this many ghosts in a row; the next hit is forced solid. Any
/// non-ghost contact resets the run.
pub const GhostStreakMax: u8 = 2;
/// After a solid hit the body needs this long before it can ghost again:
/// every solid hit re-arms the beat, so continuous solid contact never
/// phases.
pub const GhostGap: f32 = 2.0;
/// Splitter minis: 80x40, the lower one 30px below the upper.
pub const MiniW: f32 = 80;
pub const MiniH: f32 = 40;
pub const MiniGap: f32 = 30;
/// Minis fire straight down, slower than the main boss while calm.
pub const MiniFireInterval: f32 = 3.0;
pub const MiniFireIntervalPhase2: f32 = 1.6;

pub const ComboCap: u8 = 8;
/// Moving-brick groups slide at this speed, bouncing off walls and steel.
pub const MovingSpeed: f32 = 60;
/// Bumper: a static circle of this radius centered in its cell. The ball
/// bounces off the circle normal and gets a speed kick (capped). Bumpers
/// are never destroyed and never drop capsules. M4 note: fireball pierce
/// is brick-only — bumpers always bounce.
pub const BumperRadius: f32 = 20;
/// Speed added to the ball on a bumper bounce: min(speed + kick, cap).
pub const BumperKick: f32 = 30;
/// Speed added to the ball on every paddle hit (rally acceleration), capped
/// at BallSpeedCap. Resets to the base speed when the ball is lost.
pub const PaddleKick: f32 = 10;
pub const PointsPerBrick: i64 = 50;
pub const PointsTough: i64 = 100;
pub const PointsExplosive: i64 = 150;
pub const PointsBumper: i64 = 25;
pub const PointsBossHit: i64 = 100;
pub const PointsPhaseBonus: i64 = 500;
pub const PointsLevelClear: i64 = 1000;
pub const PointsBossDefeat: i64 = 5000;
pub const PointsPerSecondUnderPar: i64 = 20;

// ---------------------------------------------------------------- difficulty

pub const Difficulty = enum { easy, normal, hard };

pub const DiffConfig = struct {
    lives: i32,
    bossHp: i32,
    capsuleChance: f32, // per destroyed brick and per boss hit
};

pub fn diffConfig(d: Difficulty) DiffConfig {
    return switch (d) {
        .easy => .{ .lives = 5, .bossHp = 14, .capsuleChance = 0.33 },
        .normal => .{ .lives = 3, .bossHp = 21, .capsuleChance = 0.25 },
        .hard => .{ .lives = 1, .bossHp = 28, .capsuleChance = 0.15 },
    };
}

// ---------------------------------------------------------------- boss fights

/// The four fights stack cumulatively: boss N has every signature mechanic
/// of bosses 1..N-1 plus its own. The fight index gates the mechanics;
/// levels.bossFight maps the boss levels (4, 8, 12, 16) onto fights 1..4.
///
/// - fight 1: baseline only (the teaching fight, straight-down fire).
/// - fight 2: + mixed fire and the charger.
/// - fight 3: + the reactive ghost.
/// - fight 4: + the splitter.
pub fn bossHasCharger(fight: u8) bool {
    return fight >= 2;
}

pub fn bossHasGhost(fight: u8) bool {
    return fight >= 3;
}

pub fn bossHasSplitter(fight: u8) bool {
    return fight >= 4;
}

/// The charger cycle: idle (counting down to the next charge) -> telegraph
/// (flashes, holds position) -> diving (locked onto the paddle at dive
/// start). A dive ends two ways: a solid ball contact **above the paddle
/// row** stuns the body in place — the only stun — which then travels its
/// lane home; a dive that never catches sinks until body and trail are
/// fully off-screen, then re-enters above the screen and walks down to its
/// lane (returning, no stun) -> idle again.
pub const ChargeState = enum { idle, telegraph, diving, stunned, returning };

/// The outcome of a ball/laser hit on a boss or mini body.
pub const HitResult = enum {
    /// Damage landed (and the attacker bounces / is spent).
    solid,
    /// The ghost roll passed the hit through: no damage, no bounce.
    ghost,
    /// The hit cooldown is still running: nothing happened.
    blocked,
};

/// Music pitch for the audio layer: raised while the fireball is active,
/// restored to 1.0 when it expires. Pure hook — main.zig applies the value
/// through the audio layer, keeping the rule testable without raylib.
pub fn musicPitchFor(fireballTimer: f32) f32 {
    return if (fireballTimer > 0) FireballMusicPitch else 1.0;
}

// ---------------------------------------------------------------- entities

/// Paddle size tiers (ladder model): shrink 60 px / normal 100 px /
/// enlarge 160 px. Normal is untimed; shrink and enlarge run a single
/// shared 10 s timer that decays to normal on expiry.
pub const PaddleTier = enum { shrink, normal, enlarge };

/// The full capsule roster: 7 good, 4 curses (10 s each), 1 gamble.
pub const PowerUp = enum {
    expand,
    slow,
    laser,
    sticky,
    multiball,
    life,
    fireball,
    inverted,
    overdrive,
    paddleShrink,
    chaos,
    gamble,
};

/// Level 1 special drop pool: good-only minus fireball. No curses, no
/// gamble — level 1 stays friendly.
pub const l1CapsulePool = [_]PowerUp{ .expand, .slow, .laser, .sticky, .multiball, .life };

/// Drop pool for every other level: the full roster — good, all four
/// curses, and gamble. Uniform within the pool.
pub const capsulePool = [_]PowerUp{
    .expand,   .slow,      .laser,        .sticky, .multiball, .life, .fireball,
    .inverted, .overdrive, .paddleShrink, .chaos,  .gamble,
};

/// Gift-brick drop pool: a guaranteed drop, uniform over the good kinds
/// plus gamble. No curses.
pub const giftCapsulePool = [_]PowerUp{
    .expand, .slow, .laser, .sticky, .multiball, .life, .fireball, .gamble,
};

pub const Brick = struct {
    kind: BrickKind = .standard,
    hp: u8 = 1,
    col: u8 = 0,
    row: u8 = 0,
    rect: Rect = .{},
    alive: bool = false,
    /// Slide direction of a moving brick's group (+1 right, -1 left).
    /// Only meaningful while `kind == .moving`.
    slideDir: f32 = 1,
};

/// True when `br` is an alive moving brick inside the run covering
/// columns `colStart..colEnd` of `row`.
fn brickInMovingRun(br: Brick, row: u8, colStart: usize, colEnd: usize) bool {
    return br.alive and br.kind == .moving and br.row == row and
        br.col >= colStart and br.col <= colEnd;
}

pub const Ball = struct {
    pos: Vec2 = .{},
    /// Position at the start of the current frame. Boss projectiles test
    /// against the pos→prevPos swept segment so a fast ball can't tunnel
    /// past a shot mid-frame.
    prevPos: Vec2 = .{},
    vel: Vec2 = .{},
    radius: f32 = BallRadius,
    stuck: bool = false,
    stuckOffset: f32 = 0,
    stunTimer: f32 = 0,
};

pub const Capsule = struct {
    pos: Vec2 = .{},
    kind: PowerUp = .expand,
};

pub const LaserShot = struct {
    pos: Vec2 = .{},
};

pub const Projectile = struct {
    pos: Vec2 = .{},
    vel: Vec2 = .{},
};

pub const Boss = struct {
    /// Which fight this is (1..4); gates the stacked mechanics. See
    /// bossHasCharger / bossHasGhost / bossHasSplitter.
    fight: u8 = 1,
    hp: i32 = 0,
    maxHp: i32 = 0,
    rect: Rect = .{},
    dir: f32 = 1,
    fireTimer: f32 = 0,
    phase: u8 = 1,
    hitCooldown: f32 = 0,
    flashTimer: f32 = 0,
    active: bool = false,
    // --- charger (fight >= 2) ---
    chargeState: ChargeState = .idle,
    /// Counts down to the next charge while idle; reused as the telegraph,
    /// dive-exit and stun timer once a charge is under way.
    chargeTimer: f32 = 0,
    /// Set once a dive has applied its ladder penalty, so one dive costs the
    /// paddle one tier, not one per frame of overlap.
    diveHitPaddle: bool = false,
    /// Set when a solid ball contact ends this dive (caught mid-flight):
    /// the body is stunned in place instead of running to the floor.
    diveHitBall: bool = false,
    /// Locked at the start of the dive: velocity from the body toward the
    /// paddle's centre at that moment, normalised to BossDiveSpeed. The
    /// straight-down default keeps a force-set .diving state sane.
    diveVel: Vec2 = .init(0, BossDiveSpeed),
    // --- reactive ghost (fight >= 3) ---
    /// Consecutive ghost hits, capped by GhostStreakMax; any non-ghost
    /// contact resets the run.
    ghostStreak: u8 = 0,
    /// Countdown to the next ghost opportunity: armed at GhostGap by every
    /// solid hit, ticks on wall-clock. A ghost only lands at 0.
    ghostGate: f32 = 0,
    /// The body is phasing: translucent, not firing, and ball/laser hits
    /// pass through. Holds only while a ball is inside an idle body.
    ghosted: bool = false,
    // --- mixed fire (fight >= 2) ---
    /// Per-fire-tick cycle: 0 = aimed, 1 = -spread, 2 = +spread.
    volleyStep: u8 = 0,
    // --- splitter (fight == 4) ---
    splitDone: bool = false,
};

/// A splitter mini (fight 4). Minis are half-bosses: horizontal-only
/// movement, their own ghost burst and phase, straight-down fire while calm.
/// Exactly one mini carries the charger role; the survivor inherits it.
pub const Mini = struct {
    hp: i32 = 0,
    maxHp: i32 = 0,
    rect: Rect = .{},
    dir: f32 = 1,
    fireTimer: f32 = 0,
    phase: u8 = 1,
    hitCooldown: f32 = 0,
    flashTimer: f32 = 0,
    alive: bool = false,
    /// The mini's own lane: where a charger dive returns it after vanishing.
    homeY: f32 = 0,
    /// This mini holds the single active charger role.
    isCharger: bool = false,
    chargeState: ChargeState = .idle,
    chargeTimer: f32 = 0,
    diveHitPaddle: bool = false,
    /// Set when a solid ball contact ends this dive (see Boss.diveHitBall).
    diveHitBall: bool = false,
    /// Locked at the start of the dive (see Boss.diveVel).
    diveVel: Vec2 = .init(0, BossDiveSpeed),
    /// Ghost fields: see the Boss equivalents (minis always ghost-roll).
    ghostStreak: u8 = 0,
    ghostGate: f32 = 0,
    ghosted: bool = false,
};

// ---------------------------------------------------------------- events

pub const Event = union(enum) {
    brickDestroyed: BrickKind,
    brickCracked,
    steelBounce,
    /// A fireball pierce hit: the ball flew straight through a brick.
    fireballPierce,
    /// The combo just reached the cap and granted a fireball.
    fireballReady,
    /// Where the bounce happened (ball or laser position), so effects can
    /// spark at the right spot.
    bumperBounce: Vec2,
    wallBounce,
    paddleBounce,
    launched,
    capsuleDropped,
    capsuleCaught: PowerUp,
    laserFire,
    ballLost,
    gameOver,
    levelClear,
    bossHit,
    bossPhase,
    bossDefeat,
    victory,
    menuMove,
    bossShot,
    paddleHit,
    /// A charger began its telegraph (the dive is coming).
    bossCharge,
    /// A ghost roll passed a hit through the boss body.
    bossGhost,
    /// A dive launched: the body is swooping toward the paddle.
    bossDive,
    /// A dive ended — caught (stunned) or run out (sank off-screen).
    bossDiveEnd,
    /// A splitter mini was destroyed: it bursts at this position instead of
    /// just vanishing.
    miniDefeat: Vec2,
    /// The splitter divided into two minis.
    bossSplit,
};

pub const Input = struct {
    moveDir: f32 = 0,
    moveY: f32 = 0, // menu navigation: title rows and the pause menu options
    action: bool = false,
    pause: bool = false,
    // Touch UI selections, one-shot: main.zig sets these on the frame a tile
    // or button is tapped (see touchui.zig). Keyboard/gamepad never set them.
    selectDifficulty: ?u8 = null, // title: tap difficulty tile (0=easy..2=hard)
    openStageMenu: bool = false, // title: tap the STAGE tile → open stage select
    selectStage: ?u8 = null, // stage select: tap a grid tile (0-based) → start there
    stageBack: bool = false, // stage select: tap BACK → title
    startPressed: bool = false, // title: tap the touch START button → begin the run
    pickPause: ?u8 = null, // pause menu: 0 = CONTINUE, 1 = QUIT
};

pub const Phase = enum { title, stageSelect, playing, paused, levelClear, gameOver, victory };

/// Background music track (OGGs in src/music/, embedded at compile time).
pub const Track = enum { title, level1, level2, level3, boss, ending };

/// The brick-level theme rotation: `levelIndex % 3` cycles through the
/// three level themes.
fn levelTheme(levelIndex: usize) Track {
    return switch (levelIndex % 3) {
        1 => .level2,
        2 => .level3,
        else => .level1,
    };
}

/// Which track fits the current game state. The boss levels always play the
/// boss track; the brick levels rotate through the three level themes
/// (`levelIndex % 3`); victory, game over, and the boss-level clear screens
/// share the ending theme.
pub fn trackFor(phase: Phase, levelIndex: usize, bossActive: bool) Track {
    return switch (phase) {
        .title, .stageSelect => .title,
        .gameOver, .victory => .ending,
        // A boss level clears into the ending theme — the same theme the
        // victory screen uses — so the kill rings the jingle over music
        // instead of silence. Brick levels keep their own theme running.
        .levelClear => if (levels.bossFight(levelIndex) != null)
            .ending
        else
            levelTheme(levelIndex),
        .playing, .paused => if (bossActive)
            .boss
        else
            levelTheme(levelIndex),
    };
}

pub const MaxEvents: usize = 64;

/// Menu auto-repeat: holding a direction on the title / stage-select screens
/// repeats the step after MenuRepeatDelay, then every MenuRepeatInterval —
/// the keyboard auto-repeat feel, so walking a menu doesn't need a press per
/// step.
pub const MenuRepeatDelay: f32 = 0.4;
pub const MenuRepeatInterval: f32 = 0.12;

/// One axis of menu auto-repeat state.
const RepeatAxis = struct {
    dir: f32 = 0, // the held direction this timer tracks
    t: f32 = 0, // seconds the direction has been held
    fired: bool = false, // a repeat already fired: use the faster interval
};

// ---------------------------------------------------------------- game

pub const Game = struct {
    phase: Phase = .title,
    difficulty: Difficulty = .normal,
    stage: usize = 0, // selected stage (0-based), persists across title visits
    stageCursor: usize = 0, // stage-select grid cursor (0-based)
    menuRow: u8 = 0, // title menu cursor: 0 = difficulty, 1 = game start, 2 = stage select
    pauseMenuIndex: u8 = 0, // pause menu cursor: 0 = continue, 1 = quit
    levelIndex: usize = 0,

    score: i64 = 0,
    highScore: i64 = 0,
    /// Persistent save data (medals + high score). Owned by the game: flags
    /// are set here on clear/victory conditions, `saveDirty` tells main.zig
    /// to write it back through the native file / wasm localStorage backend.
    save: Save = .{},
    saveDirty: bool = false,
    /// No ball lost since the level started — the Flawless medal condition.
    ballLostThisLevel: bool = false,
    lives: i32 = 0,
    combo: u8 = 0,

    bricks: [levels.MAX_BRICKS]Brick = undefined,
    brickCount: usize = 0,
    balls: [MaxBalls]Ball = undefined,
    ballCount: usize = 0,
    capsules: [MaxCapsules]Capsule = undefined,
    capsuleCount: usize = 0,
    lasers: [MaxLasers]LaserShot = undefined,
    laserCount: usize = 0,
    projectiles: [MaxProjectiles]Projectile = undefined,
    projectileCount: usize = 0,
    boss: Boss = .{},
    /// Splitter minis (fight 4). Empty until the boss splits.
    minis: [2]Mini = .{ .{}, .{} },
    miniCount: usize = 0,

    paddleX: f32 = 0,

    paddleTier: PaddleTier = .normal,
    paddleSizeTimer: f32 = 0, // single slot: > 0 only while a shrink/enlarge tier is active
    slowTimer: f32 = 0,
    laserTimer: f32 = 0,
    stickyTimer: f32 = 0, // > 0: balls caught on the paddle are held (max one)
    laserCooldown: f32 = 0,
    paddleStunTimer: f32 = 0, // boss shot hit on a shrunk paddle: paddle can't move
    invertedTimer: f32 = 0, // curse: paddle input is mirrored
    overdriveTimer: f32 = 0, // curse: ball travel +25%
    chaosTimer: f32 = 0, // curse: random angle nudge on every bounce
    fireballTimer: f32 = 0, // > 0: the ball pierces non-steel bricks
    /// Guards the 8x-combo fireball grant: set once the cap is reached,
    /// cleared whenever the combo resets, so it fires exactly once per
    /// reaching the cap.
    comboFireballAwarded: bool = false,

    // Sign of the last paddle movement; every ball release fires this way.
    // Initialized to right when a game starts from the title, and it
    // persists across level starts.
    paddleDir: f32 = 1,

    levelTime: f32 = 0,

    events: [MaxEvents]Event = undefined,
    eventCount: usize = 0,

    prevAction: bool = false,
    prevPause: bool = false,
    prevMoveDir: f32 = 0,
    prevMoveY: f32 = 0,

    // Menu auto-repeat (title + stage select): holding a direction repeats
    // the step like keyboard auto-repeat. See repeatAxis.
    repX: RepeatAxis = .{},
    repY: RepeatAxis = .{},

    // last level-clear tally (for the level clear screen)
    lastTimeBonus: i64 = 0,

    rng: std.Random.DefaultPrng = undefined,

    pub fn init(seed: u64) Game {
        return .{ .rng = std.Random.DefaultPrng.init(seed) };
    }

    /// Install the loaded save (main.zig reads it from the native file /
    /// wasm localStorage at startup). Mirrors the stored high score into
    /// the session field and clears the dirty flag.
    pub fn loadSave(self: *Game, s: Save) void {
        self.save = s;
        self.highScore = s.highScore;
        self.saveDirty = false;
    }

    /// The medal set of the currently selected difficulty — the stage
    /// select grid draws pips from it, so switching difficulty swaps the
    /// displayed set.
    pub fn difficultyMedals(self: *const Game) *const save_mod.Medal {
        return &self.save.medals[@backingInt(self.difficulty)];
    }

    /// Bank the session score into the save's high score (and the mirrored
    /// session field). Called wherever a run ends or is abandoned.
    fn bankHighScore(self: *Game) void {
        if (self.score > self.save.highScore) {
            self.save.highScore = self.score;
            self.saveDirty = true;
        }
        self.highScore = @max(self.highScore, self.score);
    }

    /// Final boss down: award the final level's medals plus Champion, bank
    /// the score, show the victory screen.
    fn winGame(self: *Game) void {
        const medals = &self.save.medals[@backingInt(self.difficulty)];
        if (!medals.champion) {
            medals.champion = true;
            self.saveDirty = true;
        }
        // The final boss level earns Speedrun/Flawless like any other clear
        // (awardLevelMedals marks the save dirty when a flag actually flips).
        self.awardLevelMedals(levels.parTimes[self.levelIndex]);
        self.bankHighScore();
        self.phase = .victory;
    }

    /// A boss (or the last splitter mini) is down. The level-clear jingle
    /// rings at the moment of death for every fight, over the ending theme.
    /// The final boss wins the game; the earlier bosses clear the level like
    /// any brick level — the clear screen then advances to the next fight.
    fn bossDown(self: *Game) void {
        self.score += PointsBossDefeat;
        self.emit(.bossDefeat);
        self.emit(.victory);
        if (self.levelIndex == levels.LEVEL_COUNT - 1) {
            self.winGame();
        } else {
            self.clearLevel();
        }
    }

    /// Start a fresh run at the selected stage: score reset, full lives for
    /// the difficulty, serve to the right.
    fn beginRun(self: *Game) void {
        self.score = 0;
        self.combo = 0;
        self.lives = diffConfig(self.difficulty).lives;
        self.paddleDir = 1; // a fresh game always serves to the right
        self.startLevel(self.stage);
    }

    pub fn startLevel(self: *Game, index: usize) void {
        self.levelIndex = index;
        self.phase = .playing;
        self.ballLostThisLevel = false;

        const data = levels.levelData[index];
        self.brickCount = 0;
        for (data.bricks[0..data.count], 0..) |def, i| {
            self.bricks[i] = .{
                .kind = def.kind,
                .hp = if (def.kind == .tough) 2 else 1,
                .col = def.col,
                .row = def.row,
                .rect = .init(
                    25 + @as(f32, @floatFromInt(def.col)) * 50,
                    90 + @as(f32, @floatFromInt(def.row)) * 28,
                    50,
                    24,
                ),
                .alive = true,
            };
            self.brickCount += 1;
        }

        if (levels.bossFight(index)) |fight| {
            const cfg = diffConfig(self.difficulty);
            self.boss = .{
                // The level maps onto its fight: boss levels 4, 8, 12 and
                // 16 run the stacked fights 1..4 (levels.bossFight).
                .fight = fight,
                .hp = cfg.bossHp,
                .maxHp = cfg.bossHp,
                .rect = .init((WorldW - BossSize.w) / 2, BossY, BossSize.w, BossSize.h),
                .dir = 1,
                .fireTimer = BossFireInterval,
                .phase = 1,
                .hitCooldown = 0,
                .flashTimer = 0,
                .active = true,
                .chargeTimer = self.chargeInterval(1), // the first charge rolls like the rest
            };
        } else {
            self.boss = .{};
        }
        self.miniCount = 0;
        self.minis = .{ .{}, .{} };

        self.capsuleCount = 0;
        self.laserCount = 0;
        self.projectileCount = 0;
        self.paddleTier = .normal;
        self.paddleSizeTimer = 0;
        self.slowTimer = 0;
        self.laserTimer = 0;
        self.stickyTimer = 0;
        self.laserCooldown = 0;
        self.paddleStunTimer = 0;
        self.invertedTimer = 0;
        self.overdriveTimer = 0;
        self.chaosTimer = 0;
        self.fireballTimer = 0;
        self.comboFireballAwarded = false;
        self.combo = 0;
        self.levelTime = 0;
        self.eventCount = 0;
        self.paddleX = (WorldW - PaddleW) / 2;
        self.spawnStuckBall();
    }

    pub fn scoreForBrick(kind: BrickKind, combo: u8) i64 {
        const mult = @min(combo, ComboCap);
        const base: i64 = switch (kind) {
            .standard, .moving, .gift => PointsPerBrick,
            .tough => PointsTough,
            .steel => 0, // steel is never destroyed; bounces score nothing
            .explosive => PointsExplosive,
            .bumper => PointsBumper, // scored on every bounce; never destroyed
        };
        return base * @as(i64, mult);
    }

    pub fn timeBonusFor(elapsed: f32, par: f32) i64 {
        const under = par - elapsed;
        if (under <= 0) return 0;
        return @as(i64, @intFromFloat(@floor(under))) * PointsPerSecondUnderPar;
    }

    /// Auto-repeat for one held menu axis: true on the frame a repeat fires.
    /// The first repeat waits MenuRepeatDelay, subsequent ones
    /// MenuRepeatInterval; releasing or switching direction restarts the
    /// delay. Only called on the screens that walk menus.
    fn repeatAxis(dt: f32, held: f32, axis: *RepeatAxis) bool {
        if (held != axis.dir) {
            axis.* = .{ .dir = held };
            return false;
        }
        if (held == 0) return false;
        axis.t += dt;
        const threshold = if (axis.fired) MenuRepeatInterval else MenuRepeatDelay;
        if (axis.t < threshold) return false;
        axis.t = 0;
        axis.fired = true;
        return true;
    }

    pub fn update(self: *Game, dt: f32, input: Input) void {
        const actionEdge = input.action and !self.prevAction;
        const pauseEdge = input.pause and !self.prevPause;
        const moveEdge = input.moveDir != 0 and input.moveDir != self.prevMoveDir;
        const moveYEdge = input.moveY != 0 and input.moveY != self.prevMoveY;
        self.prevAction = input.action;
        self.prevPause = input.pause;
        self.prevMoveDir = input.moveDir;
        self.prevMoveY = input.moveY;

        // Menu auto-repeat: extra steps while a direction is held, on the
        // two screens that walk menus. Elsewhere the timers reset so a
        // direction held into a menu starts fresh.
        var repX = false;
        var repY = false;
        if (self.phase == .title or self.phase == .stageSelect) {
            repX = repeatAxis(dt, input.moveDir, &self.repX);
            repY = repeatAxis(dt, input.moveY, &self.repY);
        } else {
            self.repX = .{};
            self.repY = .{};
        }

        switch (self.phase) {
            .title => {
                // Touch: tapping a tile selects its value directly (no row
                // cursor on touch — the tiles ARE the menu). The STAGE tile
                // opens the stage-select screen.
                if (input.selectDifficulty) |d| {
                    const next: Difficulty = switch (d) {
                        0 => .easy,
                        1 => .normal,
                        2 => .hard,
                        else => self.difficulty,
                    };
                    if (next != self.difficulty) {
                        self.difficulty = next;
                        self.emit(.menuMove);
                    }
                }
                if (input.openStageMenu) self.openStageSelect();
                // Keyboard/gamepad: up/down walks the three rows (wrap);
                // left/right changes the difficulty row's option (clamped).
                // The GAME START and STAGE SELECT rows are single-option
                // confirm rows.
                if (moveYEdge or repY) {
                    self.menuRow = if (input.moveY > 0)
                        (self.menuRow + 1) % 3
                    else
                        (self.menuRow + 2) % 3;
                    self.emit(.menuMove);
                }
                if ((moveEdge or repX) and self.menuRow == 0) {
                    const next = if (input.moveDir > 0)
                        harder(self.difficulty)
                    else if (input.moveDir < 0)
                        easier(self.difficulty)
                    else
                        self.difficulty;
                    if (next != self.difficulty) {
                        self.difficulty = next;
                        self.emit(.menuMove);
                    }
                }
                // Touch START taps confirm directly: a hybrid user may have
                // moved the keyboard cursor onto the STAGE SELECT row, and
                // START must still start the run from there.
                if (input.startPressed) {
                    self.beginRun();
                } else if (actionEdge) {
                    if (self.menuRow == 2) {
                        self.openStageSelect();
                    } else {
                        self.beginRun();
                    }
                }
            },
            .stageSelect => {
                // Grid cursor: left/right ±1, up/down ±8 (one grid row),
                // clamped to the level count. Every stage is selectable —
                // no unlock gating. Held directions repeat (see repeatAxis).
                if (moveEdge or repX) {
                    const next: ?usize = if (input.moveDir > 0 and self.stageCursor + 1 < levels.LEVEL_COUNT)
                        self.stageCursor + 1
                    else if (input.moveDir < 0 and self.stageCursor > 0)
                        self.stageCursor - 1
                    else
                        null;
                    if (next) |s| {
                        self.stageCursor = s;
                        self.emit(.menuMove);
                    }
                }
                if (moveYEdge or repY) {
                    const next: ?usize = if (input.moveY > 0 and self.stageCursor + 8 < levels.LEVEL_COUNT)
                        self.stageCursor + 8
                    else if (input.moveY < 0 and self.stageCursor >= 8)
                        self.stageCursor - 8
                    else
                        null;
                    if (next) |s| {
                        self.stageCursor = s;
                        self.emit(.menuMove);
                    }
                }
                // Confirm: touch taps a grid tile (start right there), the
                // action button starts at the cursor.
                if (input.selectStage) |s| {
                    if (s < levels.LEVEL_COUNT) {
                        self.stage = s;
                        self.stageCursor = s;
                        self.beginRun();
                    }
                } else if (actionEdge) {
                    self.stage = self.stageCursor;
                    self.beginRun();
                }
                // Back: the pause key or the BACK button returns to the
                // title (skipped when a confirm above already started a run).
                if (self.phase == .stageSelect and (pauseEdge or input.stageBack)) {
                    self.phase = .title;
                    self.emit(.menuMove);
                }
            },
            .playing => self.updatePlaying(dt, input, actionEdge, pauseEdge),
            .paused => {
                // up/down moves the cursor between CONTINUE and QUIT; the
                // action button confirms. The pause key always resumes,
                // wherever the cursor is.
                if (moveYEdge) {
                    self.pauseMenuIndex = 1 - self.pauseMenuIndex;
                    self.emit(.menuMove);
                }
                if (actionEdge) {
                    if (self.pauseMenuIndex == 0) {
                        self.phase = .playing;
                    } else {
                        self.bankHighScore();
                        self.phase = .title;
                    }
                }
                if (pauseEdge) self.phase = .playing;
                // Touch: the CONTINUE / QUIT buttons execute directly. Handled
                // last so an explicit button tap wins over a same-frame pause
                // toggle (two thumbs can land on both at once).
                if (input.pickPause) |p| {
                    if (p == 0) {
                        self.phase = .playing;
                    } else {
                        self.bankHighScore();
                        self.phase = .title;
                    }
                }
            },
            .levelClear => {
                if (actionEdge) self.startLevel(self.levelIndex + 1);
            },
            .gameOver, .victory => {
                if (actionEdge) self.phase = .title;
            },
        }
    }

    pub fn drainEvents(self: *Game, out: []Event) usize {
        const n = @min(out.len, self.eventCount);
        @memcpy(out[0..n], self.events[0..n]);
        self.eventCount = 0;
        return n;
    }

    pub fn paddleRect(self: *const Game) Rect {
        const w = switch (self.paddleTier) {
            .shrink => PaddleWShrunk,
            .normal => PaddleW,
            .enlarge => PaddleWExpanded,
        };
        return Rect.init(self.paddleX, PaddleY, w, PaddleH);
    }

    // ---------------------------------------------------------------- private

    /// Boss projectile / ram hit: descend one tier. enlarge -> normal
    /// (cancels the enlarge timer); normal -> shrink (starts the 10 s
    /// timer); shrink -> stun, the shrink timer keeps running.
    fn ladderDescend(self: *Game) void {
        switch (self.paddleTier) {
            .enlarge => {
                self.paddleTier = .normal;
                self.paddleSizeTimer = 0;
            },
            .normal => {
                self.paddleTier = .shrink;
                self.paddleSizeTimer = PaddleTierDuration;
            },
            .shrink => self.paddleStunTimer = PaddleStunTime,
        }
    }

    /// Expand capsule: climb one tier. shrink -> normal (no timer);
    /// normal -> enlarge (starts the 10 s timer); enlarge -> refresh.
    fn ladderAscend(self: *Game) void {
        switch (self.paddleTier) {
            .shrink => {
                self.paddleTier = .normal;
                self.paddleSizeTimer = 0;
            },
            .normal => {
                self.paddleTier = .enlarge;
                self.paddleSizeTimer = PaddleTierDuration;
            },
            .enlarge => self.paddleSizeTimer = PaddleTierDuration,
        }
    }

    /// Paddle-shrink curse: descend one tier. enlarge -> normal (no
    /// timer); normal or shrink -> shrink with the timer cancelled and
    /// restarted. No stun: only boss hits stun.
    fn ladderCurseShrink(self: *Game) void {
        switch (self.paddleTier) {
            .enlarge => {
                self.paddleTier = .normal;
                self.paddleSizeTimer = 0;
            },
            .normal, .shrink => {
                self.paddleTier = .shrink;
                self.paddleSizeTimer = PaddleTierDuration;
            },
        }
    }

    /// Chaos curse: a small random angle in [-ChaosNudgeMaxDeg, +ChaosNudgeMaxDeg].
    fn chaosNudge(self: *Game) f32 {
        const maxRad = ChaosNudgeMaxDeg * std.math.pi / 180.0;
        return (self.rng.random().float(f32) * 2.0 - 1.0) * maxRad;
    }

    fn harder(d: Difficulty) Difficulty {
        return switch (d) {
            .easy => .normal,
            .normal => .hard,
            .hard => .hard,
        };
    }

    /// Open the stage-select screen: the grid cursor starts on the last
    /// selected stage.
    fn openStageSelect(self: *Game) void {
        self.stageCursor = @min(self.stage, levels.LEVEL_COUNT - 1);
        self.phase = .stageSelect;
        self.emit(.menuMove);
    }

    fn easier(d: Difficulty) Difficulty {
        return switch (d) {
            .easy => .easy,
            .normal => .easy,
            .hard => .normal,
        };
    }

    fn speedOf(v: Vec2) f32 {
        return @sqrt(v.x * v.x + v.y * v.y);
    }

    /// A laser bolt is LaserHalfWidth*2 px wide: it hits when its horizontal
    /// span overlaps the target rect, matching the drawn width.
    fn laserHitsRect(pos: Vec2, r: Rect) bool {
        return pos.y >= r.y and pos.y <= r.y + r.h and
            pos.x + LaserHalfWidth >= r.x and pos.x - LaserHalfWidth <= r.x + r.w;
    }

    /// True while a mini is phasing: ghosted **and** idle (the mini mirror
    /// of Game.bossPhasing — a charge always wins over the ghost).
    fn miniPhasing(m: *const Mini) bool {
        return m.ghosted and m.chargeState == .idle;
    }

    fn rectsOverlap(a: Rect, b: Rect) bool {
        return a.x < b.x + b.w and a.x + a.w > b.x and
            a.y < b.y + b.h and a.y + a.h > b.y;
    }

    fn emit(self: *Game, e: Event) void {
        if (self.eventCount < MaxEvents) {
            self.events[self.eventCount] = e;
            self.eventCount += 1;
        }
    }

    fn spawnStuckBall(self: *Game) void {
        const pw = self.paddleRect().w;
        const pos = Vec2.init(self.paddleX + pw / 2, PaddleY - BallRadius);
        self.balls[0] = .{
            .pos = pos,
            .prevPos = pos,
            .vel = .{},
            .radius = BallRadius,
            .stuck = true,
            .stuckOffset = 0,
        };
        self.ballCount = 1;
    }

    fn launchBall(self: *Game, b: *Ball) void {
        const base = BaseBallSpeed;
        // Every release fires in the last paddle movement direction.
        const angle = std.math.pi * 75.0 / 180.0;
        b.vel = Vec2.init(self.paddleDir * @cos(angle) * base, -@sin(angle) * base);
        b.stuck = false;
        b.stunTimer = 0;
    }

    /// Release every held (stuck) ball in the last paddle direction.
    fn releaseHeldBalls(self: *Game) void {
        for (self.balls[0..self.ballCount]) |*b| {
            if (b.stuck) {
                self.launchBall(b);
                self.emit(.launched);
            }
        }
    }

    /// True when some ball currently occupies the one hold slot.
    fn anyBallHeld(self: *const Game) bool {
        for (self.balls[0..self.ballCount]) |*b| {
            if (b.stuck) return true;
        }
        return false;
    }

    /// Bricks that still must be destroyed to clear the level. Steel and
    /// bumpers are indestructible, so they never count — otherwise levels
    /// with them could never be beaten.
    fn aliveBrickCount(self: *const Game) usize {
        var n: usize = 0;
        for (self.bricks[0..self.brickCount]) |b| {
            if (b.alive and b.kind != .steel and b.kind != .bumper) n += 1;
        }
        return n;
    }

    fn updatePlaying(self: *Game, dt: f32, input: Input, actionEdge: bool, pauseEdge: bool) void {
        if (pauseEdge) {
            self.pauseMenuIndex = 0; // always open on CONTINUE
            self.phase = .paused;
            return;
        }

        self.levelTime += dt;
        // The paddle size timer is a single slot: when it runs out the tier
        // decays to normal.
        if (self.paddleSizeTimer > 0) {
            self.paddleSizeTimer = @max(0, self.paddleSizeTimer - dt);
            if (self.paddleSizeTimer == 0) self.paddleTier = .normal;
        }
        self.slowTimer = @max(0, self.slowTimer - dt);
        self.laserTimer = @max(0, self.laserTimer - dt);
        self.laserCooldown = @max(0, self.laserCooldown - dt);
        self.paddleStunTimer = @max(0, self.paddleStunTimer - dt);
        self.invertedTimer = @max(0, self.invertedTimer - dt);
        self.overdriveTimer = @max(0, self.overdriveTimer - dt);
        self.chaosTimer = @max(0, self.chaosTimer - dt);
        self.fireballTimer = @max(0, self.fireballTimer - dt);
        const hadSticky = self.stickyTimer > 0;
        self.stickyTimer = @max(0, self.stickyTimer - dt);
        // Sticky ran out: nothing stays held, every held ball goes now.
        if (hadSticky and self.stickyTimer == 0) self.releaseHeldBalls();

        const pr = self.paddleRect();
        if (self.paddleStunTimer <= 0) {
            // The inverted curse mirrors paddle input.
            const dir = if (self.invertedTimer > 0) -input.moveDir else input.moveDir;
            const oldX = self.paddleX;
            self.paddleX = std.math.clamp(self.paddleX + dir * PaddleSpeed * dt, 0, WorldW - pr.w);
            // Remember which way the paddle actually moved: releases fire
            // that way.
            const dx = self.paddleX - oldX;
            if (dx != 0) self.paddleDir = if (dx > 0) 1 else -1;
        }

        if (actionEdge) self.releaseHeldBalls();
        // Autofire: while the laser is active, shots go out on the cooldown
        // cadence without any button press.
        if (self.laserTimer > 0 and self.laserCooldown <= 0 and self.laserCount < MaxLasers) {
            self.lasers[self.laserCount] = .{
                .pos = .init(self.paddleX + pr.w / 2, PaddleY),
            };
            self.laserCount += 1;
            self.laserCooldown = LaserCooldown;
            self.emit(.laserFire);
        }

        // Moving bricks slide before the balls step, so collisions always
        // use the current positions.
        self.updateMovingBricks(dt);

        var bi: usize = 0;
        while (bi < self.ballCount) {
            const b = &self.balls[bi];
            // Snapshot the frame-start position: updateProjectiles tests
            // shots against the pos→prevPos swept segment.
            b.prevPos = b.pos;
            if (b.stuck) {
                b.pos.x = self.paddleX + pr.w / 2 + b.stuckOffset;
                b.pos.y = PaddleY - b.radius;
                bi += 1;
                continue;
            }
            if (b.stunTimer > 0) {
                b.stunTimer = @max(0, b.stunTimer - dt);
                bi += 1;
                continue;
            }
            self.stepBallCollide(b, dt);
            if (b.pos.y > WorldH) {
                self.balls[bi] = self.balls[self.ballCount - 1];
                self.ballCount -= 1;
                continue;
            }
            bi += 1;
        }
        self.updateCapsules(dt);
        self.updateLasers(dt);
        self.updateProjectiles(dt);
        if (self.boss.active and self.phase == .playing) self.updateBoss(dt);
        if (self.miniCount > 0 and self.phase == .playing) self.updateMinis(dt);

        if (self.phase == .playing and levels.bossFight(self.levelIndex) == null and self.aliveBrickCount() == 0) {
            self.clearLevel();
        }
        // The ball-loss check runs last: a laser kill or a laser brick-clear
        // this frame ends the level before the loss is booked, so a fatal
        // loss on that frame is forgiven (see loseLife).
        if (self.ballCount == 0) self.loseLife();
    }

    fn stepBallCollide(self: *Game, b: *Ball, dt: f32) void {
        // Slow and overdrive scale the travel speed; the stored velocity keeps
        // its magnitude so both effects compose and expire cleanly.
        var factor: f32 = 1.0;
        if (self.slowTimer > 0) factor *= 0.8;
        if (self.overdriveTimer > 0) factor *= OverdriveFactor;
        const s = speedOf(b.vel);
        const scaled = Vec2.init(b.vel.x * factor, b.vel.y * factor);

        var rects: [levels.MAX_BRICKS]Rect = undefined;
        var map: [levels.MAX_BRICKS]u16 = undefined;
        var pierceFlags: [levels.MAX_BRICKS]bool = undefined;
        var n: usize = 0;
        var circles: [levels.MAX_BRICKS]physics.Circle = undefined;
        var cn: usize = 0;
        for (self.bricks[0..self.brickCount], 0..) |br, i| {
            if (!br.alive) continue;
            if (br.kind == .bumper) {
                // Bumpers collide as circles, not rects: the ball is pushed
                // out and reflected off the circle normal inside stepBall.
                // Fireball pierce is brick-only — bumpers always bounce.
                circles[cn] = physics.Circle.init(
                    .init(br.rect.x + br.rect.w / 2, br.rect.y + br.rect.h / 2),
                    BumperRadius,
                );
                cn += 1;
            } else {
                rects[n] = br.rect;
                map[n] = @intCast(i);
                // Fireball: every non-steel brick is pierced — the hit is
                // recorded, the ball flies straight through.
                pierceFlags[n] = self.fireballTimer > 0 and br.kind != .steel;
                n += 1;
            }
        }

        const oldPos = b.pos;
        const r = physics.stepBall(b.pos, scaled, b.radius, dt, WorldW, rects[0..n], pierceFlags[0..n], circles[0..cn]);
        b.pos = r.pos;
        const ns = speedOf(r.vel);
        if (ns > 0) b.vel = Vec2.init(r.vel.x * s / ns, r.vel.y * s / ns);
        if (r.wallHits > 0) self.emit(.wallBounce);

        // Chaos curse: every wall/brick/bumper *bounce* gets a small random
        // angle nudge; the never-fully-horizontal guard is re-applied
        // afterwards. A fireball pierce-through is not a bounce — the ball is
        // never reflected off a pierced brick — so it must not count here.
        var brickBounces: usize = 0;
        for (0..r.hitCount) |hi| {
            if (!pierceFlags[r.hits[hi].index]) brickBounces += 1;
        }
        if (self.chaosTimer > 0 and (r.wallHits > 0 or brickBounces > 0 or r.bumperHitCount > 0)) {
            b.vel = physics.nudgeAngle(b.vel, self.chaosNudge());
            physics.enforceMinVertical(&b.vel, s);
        }

        var hi: usize = 0;
        while (hi < r.hitCount) : (hi += 1) {
            const idx = map[r.hits[hi].index];
            if (!self.bricks[idx].alive) continue;
            if (pierceFlags[r.hits[hi].index]) {
                // Fireball pierce: destroy outright (tough included — the
                // hp check is bypassed) and mark the pass-through. The ball
                // was never reflected, so there is nothing else to do.
                self.emit(.fireballPierce);
                self.destroyBrick(idx);
            } else {
                self.hitBrick(idx);
            }
        }

        // Bumper bounces: the reflection already happened inside stepBall;
        // award each hit (speed kick + combo + score). M4 note: fireball
        // pierce is brick-only — bumpers always bounce.
        var bh: usize = 0;
        while (bh < r.bumperHitCount) : (bh += 1) {
            self.awardBumperHit(b);
        }

        const pr = self.paddleRect();
        if (b.vel.y > 0) {
            // The paddle is not in stepBall's substep set, so a ball at the
            // speed cap can cross the whole 28 px catch band in one frame and
            // miss it. Also test the midpoint of this frame's travel: a jump
            // that spans the band always lands inside it at its midpoint.
            var hitPos: ?Vec2 = null;
            if (physics.ballRectCollision(b.pos, b.radius, pr) != null) {
                hitPos = b.pos;
            } else {
                const mid = Vec2.init((oldPos.x + b.pos.x) * 0.5, (oldPos.y + b.pos.y) * 0.5);
                if (physics.ballRectCollision(mid, b.radius, pr) != null) hitPos = mid;
            }
            if (hitPos) |hp| {
                const offset = (hp.x - (pr.x + pr.w / 2)) / (pr.w / 2);
                // Rally acceleration: every paddle hit adds PaddleKick to the
                // ball's stored speed (capped). Read the ball's *current* speed,
                // not the frame-start `s`, so a bumper kick that landed earlier
                // this frame is kept instead of discarded.
                const kick = @min(speedOf(b.vel) + PaddleKick, BallSpeedCap);
                b.vel = physics.paddleBounce(kick, offset);
                // Chaos curse: nudge the bounce, then clamp so the ball
                // always leaves the paddle upward with at least the minimum
                // vertical component (no near-horizontal or downward exits).
                if (self.chaosTimer > 0) {
                    b.vel = physics.nudgeAngle(b.vel, self.chaosNudge());
                    physics.enforceUpward(&b.vel, kick);
                }
                b.pos.y = pr.y - b.radius;
                self.combo = 0;
                self.comboFireballAwarded = false;
                self.emit(.paddleBounce);
                // One hold slot: with a ball already held, extras bounce off.
                if (self.stickyTimer > 0 and !self.anyBallHeld()) {
                    b.stuck = true;
                    b.stuckOffset = hp.x - (pr.x + pr.w / 2);
                    b.vel = .{};
                }
            }
        }

        // A phasing body lets the ball straight through: no hit, no bounce.
        if (self.boss.active and !self.bossPhasing()) {
            if (physics.ballRectCollision(b.pos, b.radius, self.boss.rect)) |col| {
                // Ghost rolls pass the ball through: no damage, no bounce.
                // Solid and blocked hits bounce off the body as before.
                const res = self.hitBoss(if (self.fireballTimer > 0) 2 else 1);
                if (res != .ghost) {
                    self.bounceOffBody(b, col);
                    // A solid contact ends a dive in flight (the catch):
                    // stepCharge turns this into a place-stun.
                    if (self.boss.chargeState == .diving) self.boss.diveHitBall = true;
                }
            }
        }

        // Splitter minis: same hit rules as the boss body.
        for (self.minis[0..self.miniCount], 0..) |*m, mi| {
            if (!m.alive) continue;
            if (miniPhasing(m)) continue; // phasing: pass through
            if (physics.ballRectCollision(b.pos, b.radius, m.rect)) |col| {
                const res = self.hitMini(mi, if (self.fireballTimer > 0) 2 else 1);
                if (res != .ghost) {
                    self.bounceOffBody(b, col);
                    if (m.chargeState == .diving) m.diveHitBall = true;
                }
                break;
            }
        }
    }

    /// Push a ball out of a boss/mini body and reflect it if it is moving
    /// into the surface. The body acts as a plain brick for ball velocity:
    /// the reflection mirrors the ball's own velocity off the surface normal
    /// and preserves its speed — the body's motion never feeds into it. A
    /// body can therefore push the ball around but never slow it down, and
    /// every body state (walk, return, dive, stun) is time-bounded, so even a
    /// body that catches a slowed ball only nudges it for a bounded time.
    /// Ghost hits never reach here. Chaos curse nudges these bounces too.
    fn bounceOffBody(self: *Game, b: *Ball, col: physics.Collision) void {
        b.pos.x += col.normal.x * col.depth;
        b.pos.y += col.normal.y * col.depth;
        const dot = b.vel.x * col.normal.x + b.vel.y * col.normal.y;
        if (dot < 0) b.vel = physics.reflect(b.vel, col.normal);
        if (self.chaosTimer > 0) {
            b.vel = physics.nudgeAngle(b.vel, self.chaosNudge());
            physics.enforceMinVertical(&b.vel, speedOf(b.vel));
        }
    }

    fn hitBrick(self: *Game, idx: usize) void {
        const br = &self.bricks[idx];
        switch (br.kind) {
            .steel => self.emit(.steelBounce),
            // Never damaged. The ball path awards via awardBumperHit and the
            // laser path emits from updateLasers (it knows the impact point),
            // so this branch only keeps the switch exhaustive.
            .bumper => {},
            .tough => {
                if (br.hp > 1) {
                    br.hp -= 1;
                    self.emit(.brickCracked);
                } else {
                    self.destroyBrick(idx);
                }
            },
            .standard, .explosive, .moving, .gift => self.destroyBrick(idx),
        }
    }

    /// Award a bumper bounce: speed kick to min(speed + BumperKick, cap)
    /// applied to the stored velocity (direction preserved), combo up, and
    /// score. The reflection itself already happened inside stepBall. Bumpers
    /// are never destroyed and never drop capsules.
    fn awardBumperHit(self: *Game, b: *Ball) void {
        const s = speedOf(b.vel);
        if (s > 0) {
            const ns = @min(s + BumperKick, BallSpeedCap);
            b.vel = Vec2.init(b.vel.x * ns / s, b.vel.y * ns / s);
        }
        self.bumpCombo();
        self.score += scoreForBrick(.bumper, self.combo);
        self.emit(.{ .bumperBounce = b.pos });
    }

    /// Combo increment shared by brick destruction and bumper hits. When the
    /// combo reaches the cap it grants a fireball exactly once per reaching:
    /// the awarded flag is cleared wherever the combo resets (paddle bounce,
    /// lost ball, level start), so re-reaching the cap fires again — but a
    /// combo that sits at the cap never re-triggers.
    fn bumpCombo(self: *Game) void {
        self.combo = @min(self.combo + 1, ComboCap);
        if (self.combo >= ComboCap and !self.comboFireballAwarded) {
            self.comboFireballAwarded = true;
            self.fireballTimer = FireballDuration;
            self.emit(.fireballReady);
        }
    }

    fn destroyBrick(self: *Game, idx: usize) void {
        const br = &self.bricks[idx];
        const kind = br.kind;
        br.alive = false;
        self.bumpCombo();
        self.score += scoreForBrick(kind, self.combo);
        self.emit(.{ .brickDestroyed = kind });

        if (kind == .explosive) self.explodeNeighbors(br.rect);

        if (kind == .gift) {
            // Guaranteed drop, uniform over the gift pool.
            if (self.capsuleCount < MaxCapsules) self.dropGiftCapsule(br.rect);
        } else if (kind != .steel and kind != .explosive and
            self.capsuleCount < MaxCapsules and
            self.rng.random().float(f32) < diffConfig(self.difficulty).capsuleChance)
        {
            self.dropCapsule(br.rect);
        }
    }

    /// Destroys every alive brick but steel and bumpers whose rect overlaps
    /// the blast: the explosive's cell plus one cell of margin on each side.
    /// Matching by rect rather than grid cell means a moving brick is caught
    /// only while it has actually slid into the blast, and spared once it
    /// slides back out. Bumpers are indestructible and never caught.
    fn explodeNeighbors(self: *Game, blast: Rect) void {
        const left = blast.x - 50; // one horizontal cell pitch
        const right = blast.x + blast.w + 50;
        const top = blast.y - 28; // one vertical cell pitch
        const bottom = blast.y + blast.h + 28;
        var i: usize = 0;
        while (i < self.brickCount) : (i += 1) {
            const other = &self.bricks[i];
            if (!other.alive or other.kind == .steel or other.kind == .bumper) continue;
            if (other.rect.x < right and other.rect.x + other.rect.w > left and
                other.rect.y < bottom and other.rect.y + other.rect.h > top)
            {
                self.destroyBrick(i);
            }
        }
    }

    fn dropCapsule(self: *Game, rect: Rect) void {
        // Level 1 has a friendly pool; every other level drops the full
        // roster. Uniform within the pool.
        const pool: []const PowerUp = if (self.levelIndex == 0) &l1CapsulePool else &capsulePool;
        const kind = pool[self.rng.random().intRangeAtMost(usize, 0, pool.len - 1)];
        self.spawnCapsule(rect, kind);
    }

    fn dropGiftCapsule(self: *Game, rect: Rect) void {
        // Gift bricks guarantee a drop: uniform over the good kinds plus
        // gamble.
        const kind = giftCapsulePool[self.rng.random().intRangeAtMost(usize, 0, giftCapsulePool.len - 1)];
        self.spawnCapsule(rect, kind);
    }

    fn spawnCapsule(self: *Game, rect: Rect, kind: PowerUp) void {
        self.capsules[self.capsuleCount] = .{
            .pos = .init(rect.x + rect.w / 2, rect.y + rect.h / 2),
            .kind = kind,
        };
        self.capsuleCount += 1;
        self.emit(.capsuleDropped);
    }

    fn loseLife(self: *Game) void {
        self.ballLostThisLevel = true; // kills the Flawless medal for this level
        self.emit(.ballLost);
        // The level already ended this frame (the boss died or the bricks
        // cleared): a fatal loss is averted — the life is not spent and no
        // respawn is needed.
        if (self.phase != .playing and self.lives <= 1) return;
        self.lives -= 1;
        self.combo = 0;
        self.comboFireballAwarded = false;
        if (self.lives <= 0) {
            self.phase = .gameOver;
            self.emit(.gameOver);
            self.bankHighScore();
            return;
        }
        self.paddleTier = .normal;
        self.paddleSizeTimer = 0;
        self.slowTimer = 0;
        self.laserTimer = 0;
        self.stickyTimer = 0;
        self.invertedTimer = 0;
        self.overdriveTimer = 0;
        self.chaosTimer = 0;
        self.fireballTimer = 0;
        self.paddleStunTimer = 0;
        self.capsuleCount = 0;
        self.laserCount = 0;
        self.projectileCount = 0;
        self.paddleX = (WorldW - PaddleW) / 2;
        self.spawnStuckBall();
    }

    /// Moving bricks: contiguous runs of alive `M` bricks in the same row
    /// slide together at MovingSpeed, bouncing off the side walls and off
    /// any other alive brick in the row (steel is the canonical boundary,
    /// but no group may pass through anything).
    fn updateMovingBricks(self: *Game, dt: f32) void {
        const delta = MovingSpeed * dt;
        var row: usize = 0;
        while (row < levels.MAX_ROWS) : (row += 1) {
            var col: usize = 0;
            while (col < levels.MAX_COLS) : (col += 1) {
                // Start of a run: an alive moving brick at (row, col).
                if (!self.hasMovingAt(@intCast(row), @intCast(col))) continue;
                // Extend across contiguous columns.
                var endCol = col;
                var c = col + 1;
                while (c < levels.MAX_COLS) : (c += 1) {
                    if (!self.hasMovingAt(@intCast(row), @intCast(c))) break;
                    endCol = c;
                }
                self.slideMovingRun(@intCast(row), col, endCol, delta);
                col = endCol; // skip past the run (the loop bumps col once more)
            }
        }
    }

    fn hasMovingAt(self: *const Game, row: u8, col: u8) bool {
        for (self.bricks[0..self.brickCount]) |br| {
            if (br.alive and br.kind == .moving and br.row == row and br.col == col) return true;
        }
        return false;
    }

    /// Move the run of moving bricks covering columns `colStart..colEnd` of
    /// `row` by one frame's delta. When the proposed position hits a side
    /// wall or any other alive brick in the row, the whole run reverses and
    /// stays put for this frame.
    fn slideMovingRun(self: *Game, row: u8, colStart: usize, colEnd: usize, delta: f32) void {
        // The run's direction lives on every member; read it from the first.
        var dir: f32 = 1;
        for (self.bricks[0..self.brickCount]) |br| {
            if (brickInMovingRun(br, row, colStart, colEnd)) {
                dir = br.slideDir;
                break;
            }
        }
        const dx = dir * delta;

        // Bounding box of the run at its proposed new position.
        var minX: f32 = std.math.inf(f32);
        var maxX: f32 = -std.math.inf(f32);
        var y: f32 = 0;
        var h: f32 = 0;
        for (self.bricks[0..self.brickCount]) |br| {
            if (brickInMovingRun(br, row, colStart, colEnd)) {
                minX = @min(minX, br.rect.x + dx);
                maxX = @max(maxX, br.rect.x + br.rect.w + dx);
                y = br.rect.y;
                h = br.rect.h;
            }
        }

        // Blocked by a side wall or by any other alive brick in the row?
        var blocked = minX < 0 or maxX > WorldW;
        if (!blocked) {
            for (self.bricks[0..self.brickCount]) |br| {
                if (br.alive and br.row == row and !brickInMovingRun(br, row, colStart, colEnd) and
                    minX < br.rect.x + br.rect.w and maxX > br.rect.x and
                    y < br.rect.y + br.rect.h and y + h > br.rect.y)
                {
                    blocked = true;
                    break;
                }
            }
        }

        for (self.bricks[0..self.brickCount]) |*br| {
            if (!brickInMovingRun(br.*, row, colStart, colEnd)) continue;
            if (blocked) {
                br.slideDir = -dir;
            } else {
                br.rect.x += dx;
            }
        }
    }

    fn updateCapsules(self: *Game, dt: f32) void {
        const pr = self.paddleRect();
        var ci: usize = 0;
        while (ci < self.capsuleCount) {
            const c = &self.capsules[ci];
            c.pos.y += CapsuleSpeed * dt;
            if (pr.contains(c.pos)) {
                self.applyPowerUp(c.kind);
                self.capsules[ci] = self.capsules[self.capsuleCount - 1];
                self.capsuleCount -= 1;
                continue;
            }
            if (c.pos.y > WorldH) {
                self.capsules[ci] = self.capsules[self.capsuleCount - 1];
                self.capsuleCount -= 1;
                continue;
            }
            ci += 1;
        }
    }

    fn applyPowerUp(self: *Game, kind: PowerUp) void {
        switch (kind) {
            .expand => {
                self.ladderAscend();
                // Expand also lifts the boss-shot penalty: any stun ends.
                self.paddleStunTimer = 0;
            },
            .slow => self.slowTimer = EffectDuration,
            .laser => {
                self.laserTimer = EffectDuration;
                self.stickyTimer = 0;
                // Laser in hand means no sticky: anything held goes now.
                self.releaseHeldBalls();
            },
            .sticky => {
                self.stickyTimer = StickyDuration;
                self.laserTimer = 0;
            },
            .multiball => self.doMultiball(),
            .life => self.lives += 1,
            .fireball => self.fireballTimer = FireballDuration,
            .inverted => self.invertedTimer = EffectDuration,
            .overdrive => self.overdriveTimer = EffectDuration,
            .paddleShrink => self.ladderCurseShrink(),
            .chaos => self.chaosTimer = EffectDuration,
            .gamble => {
                // Instant, uniform from all 12 kinds including itself:
                // re-roll chains are allowed.
                const all = [_]PowerUp{
                    .expand,    .slow,         .laser,    .sticky,
                    .multiball, .life,         .fireball, .inverted,
                    .overdrive, .paddleShrink, .chaos,    .gamble,
                };
                const roll = all[self.rng.random().intRangeAtMost(usize, 0, all.len - 1)];
                self.applyPowerUp(roll);
            },
        }
        self.emit(.{ .capsuleCaught = kind });
    }

    fn doMultiball(self: *Game) void {
        // No ball to split: on the loss frame the capsule is caught before
        // loseLife respawns, so the capsule is simply wasted. Accepted rule.
        if (self.ballCount == 0) return;
        const src = self.balls[0];
        var i: usize = 0;
        while (i < 2 and self.ballCount < MaxBalls) : (i += 1) {
            const ang: f32 = if (i == 0) 0.5 else -0.5;
            const co = @cos(ang);
            const si = @sin(ang);
            var vel = Vec2.init(
                src.vel.x * co - src.vel.y * si,
                src.vel.x * si + src.vel.y * co,
            );
            // New balls always fan upward, even when the source ball was
            // falling; a degenerate horizontal velocity gets a slight lift.
            vel.y = -@abs(vel.y);
            if (speedOf(vel) < 1) vel = Vec2.init(0, -BaseBallSpeed);
            if (vel.y == 0) vel.y = -1;
            self.balls[self.ballCount] = .{
                .pos = src.pos,
                .prevPos = src.pos,
                .vel = vel,
                .radius = BallRadius,
                .stuck = false,
            };
            self.ballCount += 1;
        }
    }

    fn updateLasers(self: *Game, dt: f32) void {
        var li: usize = 0;
        while (li < self.laserCount) {
            const l = &self.lasers[li];
            // Substep so a slow frame (dt capped at 1/20 s → 30 px of travel)
            // can't tunnel past a 24 px-tall brick, same reason stepBall does.
            var travel = LaserSpeed * dt;
            var dead = false;
            while (travel > 0 and !dead) {
                const step = @min(travel, 12.0);
                travel -= step;
                l.pos.y -= step;
                if (l.pos.y < 0) {
                    dead = true;
                    break;
                }
                for (self.bricks[0..self.brickCount], 0..) |*br, i| {
                    if (br.alive and laserHitsRect(l.pos, br.rect)) {
                        if (br.kind == .bumper) {
                            // Absorbed: feedback at the laser's impact point.
                            self.emit(.{ .bumperBounce = l.pos });
                        } else if (br.kind != .steel) {
                            self.hitBrick(i);
                        }
                        dead = true;
                        break;
                    }
                }
                if (!dead and self.boss.active and laserHitsRect(l.pos, self.boss.rect)) {
                    // A phasing body lets the bolt through; otherwise ghost
                    // rolls pass it too, and solid and blocked hits spend it.
                    if (!self.bossPhasing()) dead = self.hitBoss(1) != .ghost;
                }
                if (!dead) {
                    for (self.minis[0..self.miniCount], 0..) |*m, mi| {
                        if (!m.alive) continue;
                        if (miniPhasing(m)) continue; // phasing: pass through
                        if (laserHitsRect(l.pos, m.rect)) {
                            dead = self.hitMini(mi, 1) != .ghost;
                            break;
                        }
                    }
                }
            }
            if (dead) {
                self.lasers[li] = self.lasers[self.laserCount - 1];
                self.laserCount -= 1;
                continue;
            }
            li += 1;
        }
    }

    fn updateProjectiles(self: *Game, dt: f32) void {
        const pr = self.paddleRect();
        var pi: usize = 0;
        while (pi < self.projectileCount) {
            const p = &self.projectiles[pi];
            // Substep so a slow frame (dt capped at 1/20 s → up to 41 px of
            // travel against a closing ball) can't tunnel past a ball or the
            // paddle, same reason updateLasers does.
            const sp = speedOf(p.vel);
            var travel = sp * dt;
            var dead = false;
            while (travel > 0 and !dead) {
                const step = @min(travel, 12.0);
                travel -= step;
                p.pos.x += p.vel.x * (step / sp);
                p.pos.y += p.vel.y * (step / sp);
                if (p.pos.y > WorldH) {
                    dead = true;
                    break;
                }
                if (pr.contains(p.pos)) {
                    // Ladder penalty: a boss shot descends the paddle one
                    // tier; a hit on an already-shrunk paddle stuns it.
                    self.ladderDescend();
                    self.emit(.paddleHit);
                    dead = true;
                    break;
                }
                for (self.balls[0..self.ballCount]) |*b| {
                    // Test against the ball's swept path this frame: the ball
                    // can move 30 px before shots are updated, so a point test
                    // at its final position misses shots it crossed mid-frame.
                    const rr = b.radius + ProjectileRadius;
                    if (physics.segPointDist(b.prevPos, b.pos, p.pos) <= rr) {
                        b.vel = Vec2.init(-b.vel.x, -b.vel.y);
                        b.stunTimer = BallStunTime;
                        dead = true;
                        break;
                    }
                }
            }
            if (dead) {
                self.projectiles[pi] = self.projectiles[self.projectileCount - 1];
                self.projectileCount -= 1;
                continue;
            }
            pi += 1;
        }
    }

    fn updateBoss(self: *Game, dt: f32) void {
        const b = &self.boss;
        b.hitCooldown = @max(0, b.hitCooldown - dt);
        b.flashTimer = @max(0, b.flashTimer - dt);
        b.ghostGate = @max(0, b.ghostGate - dt);
        // The ghost hold: ghosted survives only while the body is phasing
        // and a ball is inside it — the moment the ball is out, or a charge
        // starts, he is solid again.
        if (b.ghosted and (!self.bossPhasing() or !self.ballOverlapsRect(b.rect))) b.ghosted = false;

        // Baseline side-to-side movement. A charge under way (telegraph,
        // dive, stun) holds the boss in place instead.
        if (b.chargeState == .idle) {
            const spd = if (b.phase == 2) BossSpeedPhase2 else BossSpeed;
            b.rect.x += b.dir * spd * dt;
            // Wall bounce flips direction only — no positional snap: a body
            // that dove off-screen walks back in at patrol speed instead of
            // teleporting to the edge.
            if (b.rect.x < 0) {
                b.dir = 1;
            } else if (b.rect.x > WorldW - b.rect.w) {
                b.dir = -1;
            }
        }

        // Phase 2 at <= 50% HP. The splitter divides instead of speeding up:
        // its minis carry their own phases from here on.
        if (b.phase == 1 and b.hp * 2 <= b.maxHp) {
            if (bossHasSplitter(b.fight) and !b.splitDone and b.hp > 0) {
                self.splitBoss();
                return;
            }
            b.phase = 2;
            self.score += PointsPhaseBonus;
            self.emit(.bossPhase);
            // A charge already counting down re-arms to the faster phase-2
            // interval so the next dive comes sooner.
            if (b.chargeState == .idle) b.chargeTimer = @min(b.chargeTimer, BossChargeMaxPhase2);
        }

        if (bossHasCharger(b.fight)) {
            self.stepCharge(dt, &b.rect, &b.chargeState, &b.chargeTimer, &b.diveHitPaddle, &b.diveHitBall, &b.diveVel, b.phase, BossY);
        }

        // Fire on the cadence — but never while charging or in a ghost window.
        b.fireTimer -= dt;
        if (b.fireTimer <= 0 and b.chargeState == .idle and !b.ghosted) {
            self.fireBossShot(b);
            b.fireTimer = if (b.phase == 2) BossFireIntervalPhase2 else BossFireInterval;
        }
    }

    /// The next charge wait: a uniform roll in the phase-appropriate range.
    /// Used for every arm, the fight's first included.
    fn chargeInterval(self: *Game, phase: u8) f32 {
        const lo = if (phase == 2) BossChargeMinPhase2 else BossChargeMin;
        const hi = if (phase == 2) BossChargeMaxPhase2 else BossChargeMax;
        return lo + self.rng.random().float(f32) * (hi - lo);
    }

    /// Advance one charger's state machine, shared by the main boss and the
    /// charger mini. `phase` selects the re-arm interval once a cycle ends;
    /// `returnY` is the body's own lane — where a dive returns it after
    /// vanishing (the boss always returns to BossY; a mini to its spawn
    /// lane). The dive velocity is locked at the start of the dive, aimed at
    /// the paddle's centre from wherever the body stands (diagonals allowed).
    /// A dive ends two ways: a solid ball contact above the paddle row
    /// (`diveHitBall`) stuns the body in place, which then travels its lane
    /// home; a dive that never catches sinks until body and trail are fully
    /// off-screen, then re-enters above the screen and walks down to the
    /// lane. Travel is the `returning` state, in whichever direction the
    /// lane needs.
    fn stepCharge(
        self: *Game,
        dt: f32,
        rect: *Rect,
        state: *ChargeState,
        timer: *f32,
        diveHit: *bool,
        diveHitBall: *bool,
        diveVel: *Vec2,
        phase: u8,
        returnY: f32,
    ) void {
        switch (state.*) {
            .idle => {
                timer.* -= dt;
                if (timer.* <= 0) {
                    state.* = .telegraph;
                    timer.* = BossChargeTelegraph;
                    self.emit(.bossCharge);
                }
            },
            .telegraph => {
                timer.* -= dt;
                if (timer.* <= 0) {
                    state.* = .diving;
                    diveHit.* = false;
                    diveHitBall.* = false;
                    // Lock onto the paddle at dive start: aim from the body's
                    // centre at the paddle's centre. The total speed stays
                    // BossDiveSpeed; the paddle is always below, so the dive
                    // never points up.
                    const pr = self.paddleRect();
                    const dx = self.paddleX + pr.w / 2 - (rect.x + rect.w / 2);
                    const dy = pr.y + pr.h / 2 - (rect.y + rect.h / 2);
                    const len = @max(1.0, @sqrt(dx * dx + dy * dy));
                    diveVel.* = .init(dx / len * BossDiveSpeed, dy / len * BossDiveSpeed);
                    self.emit(.bossDive);
                }
            },
            .diving => {
                // The side walls no longer clip the dive: a diagonal body may
                // slide off-screen. A missed dive re-enters at a fresh x once
                // it sinks out; a caught body is walked back in by patrol.
                rect.x += diveVel.x * dt;
                rect.y += diveVel.y * dt;
                // Overlap with the paddle costs one ladder tier, once per dive.
                if (!diveHit.* and rectsOverlap(rect.*, self.paddleRect())) {
                    self.ladderDescend();
                    self.emit(.paddleHit);
                    diveHit.* = true;
                }
                // A solid ball contact above the paddle row ends the dive
                // here: the body is stunned in place, then flies home once
                // the stun ends. At or below the paddle row the catch never
                // stuns — the dive runs out instead of freezing over the
                // paddle.
                if (diveHitBall.* and rect.y + rect.h <= PaddleY) {
                    state.* = .stunned;
                    timer.* = BossStunTime;
                    self.emit(.bossDiveEnd);
                    return;
                }
                // Missed the ball: the dive commits — the body keeps
                // sinking until it and its trail are fully off-screen, then
                // re-enters above the screen and walks down to its lane.
                // The re-entry is an entrance, not a teleport-stun: no stun
                // on this path.
                if (rect.y >= WorldH + ChargeTrailLen) {
                    rect.x = self.rng.random().float(f32) * (WorldW - rect.w);
                    rect.y = -rect.h;
                    state.* = .returning;
                    self.emit(.bossDiveEnd);
                }
            },
            .stunned => {
                timer.* -= dt;
                if (timer.* <= 0) {
                    // A place-stun (caught mid-dive) leaves the body off its
                    // lane: fly home first. A body already at its lane (a
                    // force-set state) just re-arms.
                    if (rect.y > returnY + 0.5) {
                        state.* = .returning;
                    } else {
                        state.* = .idle;
                        timer.* = self.chargeInterval(phase);
                    }
                }
            },
            .returning => {
                // Travel the body's own lane: up after a catch stun, down
                // after a missed dive's off-screen re-entry.
                const dir: f32 = if (returnY > rect.y) 1 else -1;
                rect.y += dir * BossReturnSpeed * dt;
                if ((dir > 0 and rect.y >= returnY) or (dir < 0 and rect.y <= returnY)) {
                    rect.y = returnY;
                    state.* = .idle;
                    timer.* = self.chargeInterval(phase);
                }
            },
        }
    }

    /// Fire one boss shot. Fight 1 fires straight down; fights 2-4 run the
    /// deterministic volley cycle (aimed -> -spread -> +spread), widening to
    /// 45 degrees in phase 2. Aimed shots point at the paddle's position at
    /// fire time.
    fn fireBossShot(self: *Game, b: *Boss) void {
        if (self.projectileCount >= MaxProjectiles) return;
        const cx = b.rect.x + b.rect.w / 2;
        const cy = b.rect.y + b.rect.h;
        var vel = Vec2.init(0, ProjectileSpeed);
        if (b.fight >= 2) {
            const spread: f32 = if (b.phase == 2) 45.0 else 30.0;
            const s = @sin(spread * std.math.pi / 180.0);
            const c = @cos(spread * std.math.pi / 180.0);
            switch (b.volleyStep) {
                0 => {
                    // Aimed at the paddle centre.
                    const pcx = self.paddleX + self.paddleRect().w / 2;
                    const dx = pcx - cx;
                    const dy = PaddleY - cy;
                    const len = @max(1.0, @sqrt(dx * dx + dy * dy));
                    vel = Vec2.init(dx / len * ProjectileSpeed, dy / len * ProjectileSpeed);
                },
                1 => vel = Vec2.init(-s * ProjectileSpeed, c * ProjectileSpeed),
                else => vel = Vec2.init(s * ProjectileSpeed, c * ProjectileSpeed),
            }
            b.volleyStep = (b.volleyStep + 1) % 3;
        }
        self.projectiles[self.projectileCount] = .{
            .pos = .init(cx, cy),
            .vel = vel,
        };
        self.projectileCount += 1;
        self.emit(.bossShot);
    }

    /// Advance the 6-hit ghost burst and roll: hits 0..2 are guaranteed
    /// solid, hits 3..5 each pass through with a 50% chance. Returns true on
    /// a pass-through. The caller only invokes this when the body is not
    /// charging — charge always wins over ghosting.
    /// True when any live ball overlaps the rect — the ghost hold rule keys
    /// off this.
    fn ballOverlapsRect(self: *const Game, rect: Rect) bool {
        for (self.balls[0..self.ballCount]) |*b| {
            if (physics.ballRectCollision(b.pos, b.radius, rect) != null) return true;
        }
        return false;
    }

    /// True while the boss is phasing: ghosted **and** idle. A charge always
    /// wins over the ghost — the hold rule in updateBoss clears `ghosted`,
    /// but balls and lasers step before it, so consumers check the state
    /// too.
    fn bossPhasing(self: *const Game) bool {
        return self.boss.ghosted and self.boss.chargeState == .idle;
    }

    /// Resolve one ghost roll for a hit on a body that is not charging.
    /// Every hit rolls GhostChance, gated by the streak cap (at most
    /// GhostStreakMax ghosts in a row) and the beat (a ghost only lands
    /// GhostGap seconds after the last solid hit). On a pass-through: set
    /// the hit cooldown, mark the body ghosted, and emit. The beat and the
    /// streak are the solid path's business, not this one's. Shared by the
    /// boss and the minis so the rules stay in one place.
    fn ghostPass(self: *Game, streak: *u8, gate: *f32, ghosted: *bool, hitCooldown: *f32) bool {
        if (streak.* >= GhostStreakMax or gate.* > 0) return false;
        if (self.rng.random().float(f32) >= GhostChance) return false;
        streak.* += 1;
        hitCooldown.* = BossHitCooldown;
        ghosted.* = true;
        self.emit(.bossGhost);
        return true;
    }

    /// Resolve an incoming hit on the boss body. `dmg` is the base damage
    /// (the caller passes 2 for a fireball). Ghost rolls apply unless the
    /// boss is charging; a stun doubles the damage; the fireball only doubles
    /// *solid* hits — a ghost still passes through for nothing. A solid hit
    /// breaks the ghost run and re-arms the beat; a blocked bounce breaks
    /// the run too.
    fn hitBoss(self: *Game, dmg: i32) HitResult {
        const b = &self.boss;
        if (b.hitCooldown > 0) {
            b.ghostStreak = 0;
            return .blocked;
        }
        const charging = b.chargeState == .telegraph or b.chargeState == .diving;
        if (bossHasGhost(b.fight) and !charging) {
            if (self.ghostPass(&b.ghostStreak, &b.ghostGate, &b.ghosted, &b.hitCooldown)) return .ghost;
        }
        var d = dmg;
        if (b.chargeState == .stunned) d *= 2;
        self.damageBoss(d);
        b.ghostStreak = 0;
        b.ghostGate = GhostGap;
        return .solid;
    }

    /// Resolve an incoming hit on a mini. Same rules as the boss body: ghost
    /// rolls (minis always ghost — they only exist for fight 4), a stun
    /// doubles damage, the fireball only doubles solid hits.
    fn hitMini(self: *Game, idx: usize, dmg: i32) HitResult {
        const m = &self.minis[idx];
        if (!m.alive) return .blocked;
        if (m.hitCooldown > 0) {
            m.ghostStreak = 0;
            return .blocked;
        }
        const charging = m.chargeState == .telegraph or m.chargeState == .diving;
        if (!charging) {
            if (self.ghostPass(&m.ghostStreak, &m.ghostGate, &m.ghosted, &m.hitCooldown)) return .ghost;
        }
        var d = dmg;
        if (m.chargeState == .stunned) d *= 2;
        m.hp -= d;
        m.hitCooldown = BossHitCooldown;
        m.ghostStreak = 0;
        m.ghostGate = GhostGap;
        m.flashTimer = 0.15;
        self.score += PointsBossHit;
        self.emit(.bossHit);
        // minis drop capsules on hit, same chance and rules as the boss
        if (self.capsuleCount < MaxCapsules and
            self.rng.random().float(f32) < diffConfig(self.difficulty).capsuleChance)
        {
            self.dropCapsule(m.rect);
        }
        if (m.hp <= 0) self.killMini(idx);
        return .solid;
    }

    fn killMini(self: *Game, idx: usize) void {
        // A dive cut short by the mini's death must stop the sustained rush.
        if (self.minis[idx].chargeState == .diving) self.emit(.bossDiveEnd);
        const m = &self.minis[idx];
        // The mini bursts where it stood instead of just vanishing.
        self.emit(.{ .miniDefeat = Vec2.init(m.rect.x + m.rect.w / 2, m.rect.y + m.rect.h / 2) });
        m.alive = false;
        self.resolveMiniDeaths();
    }

    /// After any mini death: hand the single charger role to a living
    /// survivor, and win the game once both minis are gone.
    fn resolveMiniDeaths(self: *Game) void {
        if (self.miniCount == 0) return;
        // The charger role passes to a living non-charger when its holder dies.
        for (0..self.miniCount) |i| {
            const other: usize = if (i == 0) 1 else 0;
            if (!self.minis[i].alive and self.minis[i].isCharger and
                self.minis[other].alive and !self.minis[other].isCharger)
            {
                self.minis[other].isCharger = true;
                self.minis[other].chargeState = .idle;
                self.minis[other].chargeTimer = self.chargeInterval(1);
            }
        }
        var anyAlive = false;
        for (self.minis[0..self.miniCount]) |m| {
            if (m.alive) anyAlive = true;
        }
        if (!anyAlive) {
            self.bossDown();
        }
    }

    /// The splitter divides at 50% HP: the +500 phase bonus fires once and
    /// the remaining HP is split ceil/floor between two minis. The upper mini
    /// takes the boss position, the lower one sits 30px below; both are
    /// clamped to the world. The lower mini starts as the single charger.
    fn splitBoss(self: *Game) void {
        const b = &self.boss;
        // The split cuts the boss's dive short: stop the sustained rush.
        if (b.chargeState == .diving) self.emit(.bossDiveEnd);
        b.splitDone = true;
        self.score += PointsPhaseBonus;
        self.emit(.bossSplit);
        const remaining = b.hp;
        b.hp = 0;
        b.active = false;

        const cx = b.rect.x + b.rect.w / 2;
        const topX = std.math.clamp(cx - MiniW / 2, 0, WorldW - MiniW);
        const topY = std.math.clamp(b.rect.y, 0, WorldH - MiniH);
        const botY = std.math.clamp(topY + MiniH + MiniGap, 0, WorldH - MiniH);
        const topHp = @divFloor(remaining + 1, 2); // ceil
        const botHp = @divFloor(remaining, 2); // floor

        self.minis[0] = .{
            .hp = topHp,
            .maxHp = topHp,
            .rect = .init(topX, topY, MiniW, MiniH),
            .dir = 1,
            .fireTimer = MiniFireInterval,
            .phase = 1,
            .alive = topHp > 0,
            .homeY = topY,
            .isCharger = false,
            .chargeTimer = self.chargeInterval(1),
        };
        self.minis[1] = .{
            .hp = botHp,
            .maxHp = botHp,
            .rect = .init(topX, botY, MiniW, MiniH),
            .dir = -1,
            .fireTimer = MiniFireInterval,
            .phase = 1,
            .alive = botHp > 0,
            .homeY = botY,
            .isCharger = true,
            .chargeTimer = self.chargeInterval(1),
        };
        self.miniCount = 2;
        // A mini that spawned dead (remaining hp of 1) hands its role on.
        self.resolveMiniDeaths();
    }

    fn updateMinis(self: *Game, dt: f32) void {
        for (self.minis[0..self.miniCount], 0..) |*m, i| {
            _ = i;
            if (!m.alive) continue;
            m.hitCooldown = @max(0, m.hitCooldown - dt);
            m.flashTimer = @max(0, m.flashTimer - dt);
            m.ghostGate = @max(0, m.ghostGate - dt);
            // The ghost hold: see updateBoss — ghosted survives only while
            // the mini is phasing and a ball is inside it.
            if (m.ghosted and (!miniPhasing(m) or !self.ballOverlapsRect(m.rect))) m.ghosted = false;

            // Own phase 2 at 50% of its own HP: faster and more frequent fire.
            if (m.phase == 1 and m.hp * 2 <= m.maxHp) {
                m.phase = 2;
                self.score += PointsPhaseBonus;
                self.emit(.bossPhase);
            }

            // Horizontal-only movement, wall-bounce at boss speed. The charger
            // holds still while its charge is under way. The bounce flips
            // direction only — an off-screen mini walks back in instead of
            // teleporting (see updateBoss).
            if (m.chargeState == .idle) {
                const spd = if (m.phase == 2) BossSpeedPhase2 else BossSpeed;
                m.rect.x += m.dir * spd * dt;
                if (m.rect.x < 0) {
                    m.dir = 1;
                } else if (m.rect.x > WorldW - m.rect.w) {
                    m.dir = -1;
                }
            }

            if (m.isCharger) {
                self.stepCharge(dt, &m.rect, &m.chargeState, &m.chargeTimer, &m.diveHitPaddle, &m.diveHitBall, &m.diveVel, m.phase, m.homeY);
            }

            // Straight-down fire while calm: not charging, not ghosted.
            m.fireTimer -= dt;
            if (m.fireTimer <= 0 and m.chargeState == .idle and !m.ghosted) {
                if (self.projectileCount < MaxProjectiles) {
                    self.projectiles[self.projectileCount] = .{
                        .pos = .init(m.rect.x + m.rect.w / 2, m.rect.y + m.rect.h),
                        .vel = .init(0, ProjectileSpeed),
                    };
                    self.projectileCount += 1;
                    self.emit(.bossShot);
                }
                m.fireTimer = if (m.phase == 2) MiniFireIntervalPhase2 else MiniFireInterval;
            }
        }
    }

    /// Deal `dmg` to the boss (1 normally, 2 while the fireball is active).
    fn damageBoss(self: *Game, dmg: i32) void {
        if (self.boss.hitCooldown > 0) return;
        self.boss.hp -= dmg;
        self.boss.hitCooldown = BossHitCooldown;
        self.boss.flashTimer = 0.15;
        self.score += PointsBossHit;
        self.emit(.bossHit);
        // boss drops capsules on hit, same chance and rules as bricks
        if (self.capsuleCount < MaxCapsules and
            self.rng.random().float(f32) < diffConfig(self.difficulty).capsuleChance)
        {
            self.dropCapsule(self.boss.rect);
        }
        if (self.boss.hp <= 0) {
            // A dive cut short by the killing blow must stop the sustained rush.
            if (self.boss.chargeState == .diving) self.emit(.bossDiveEnd);
            self.bossDown();
        }
    }

    fn clearLevel(self: *Game) void {
        const par = levels.parTimes[self.levelIndex];
        const bonus = timeBonusFor(self.levelTime, par);
        self.lastTimeBonus = bonus;
        self.score += PointsLevelClear + bonus;
        self.awardLevelMedals(par);
        self.phase = .levelClear;
        self.emit(.levelClear);
    }

    /// Medals for a cleared level, on the current difficulty's set:
    /// Speedrun when the clock beat par (same boundary as the time bonus:
    /// exactly par is *not* under), Flawless when no ball was lost. Flags
    /// only ever turn on, and only a real flip marks the save dirty — a
    /// replay of an already-medalled level writes nothing.
    fn awardLevelMedals(self: *Game, par: f32) void {
        comptime if (levels.LEVEL_COUNT > save_mod.LevelSlots) {
            @compileError("more levels than save.zig medal slots");
        };
        const medals = &self.save.medals[@backingInt(self.difficulty)];
        if (self.levelTime < par and !medals.speedrun[self.levelIndex]) {
            medals.speedrun[self.levelIndex] = true;
            self.saveDirty = true;
        }
        if (!self.ballLostThisLevel and !medals.flawless[self.levelIndex]) {
            medals.flawless[self.levelIndex] = true;
            self.saveDirty = true;
        }
    }
};

// ------------------------------------------------------------------ tests

const testing = std.testing;

fn startedGame(seed: u64, diff: Difficulty) Game {
    var g = Game.init(seed);
    const steps: i32 = switch (diff) {
        .easy => -1,
        .normal => 0,
        .hard => 1,
    };
    var i: i32 = 0;
    while (i < @abs(steps)) : (i += 1) {
        const dir: f32 = if (steps > 0) 1 else -1;
        g.update(0.016, .{ .moveDir = dir });
        g.update(0.016, .{});
    }
    g.update(0.016, .{ .action = true }); // confirm on title
    return g;
}

fn putBall(g: *Game, x: f32, y: f32, vx: f32, vy: f32) void {
    g.balls[0] = .{
        .pos = .init(x, y),
        .vel = .init(vx, vy),
        .radius = BallRadius,
        .stuck = false,
    };
    g.ballCount = 1;
}

fn putBrick(g: *Game, idx: usize, kind: BrickKind, col: u8, row: u8) void {
    g.bricks[idx] = .{
        .kind = kind,
        .hp = if (kind == .tough) 2 else 1,
        .col = col,
        .row = row,
        .rect = .init(
            25 + @as(f32, @floatFromInt(col)) * 50,
            90 + @as(f32, @floatFromInt(row)) * 28,
            50,
            24,
        ),
        .alive = true,
    };
    if (g.brickCount <= idx) g.brickCount = idx + 1;
}

fn give(g: *Game, kind: PowerUp) void {
    g.capsules[g.capsuleCount] = .{
        .pos = .init(g.paddleX + 50, PaddleY),
        .kind = kind,
    };
    g.capsuleCount += 1;
}

fn hasEvent(g: *const Game, e: Event) bool {
    for (g.events[0..g.eventCount]) |ev| {
        if (std.meta.eql(ev, e)) return true;
    }
    return false;
}

/// Like hasEvent, but matches on the variant tag only — for variants whose
/// payload (e.g. a position) the test doesn't care about.
fn hasEventTag(g: *const Game, tag: std.meta.Tag(Event)) bool {
    for (g.events[0..g.eventCount]) |ev| {
        if (std.meta.activeTag(ev) == tag) return true;
    }
    return false;
}

fn speed(v: Vec2) f32 {
    return @sqrt(v.x * v.x + v.y * v.y);
}

test "difficulty configs match spec" {
    try testing.expectEqual(diffConfig(.easy), DiffConfig{ .lives = 5, .bossHp = 14, .capsuleChance = 0.33 });
    try testing.expectEqual(diffConfig(.normal), DiffConfig{ .lives = 3, .bossHp = 21, .capsuleChance = 0.25 });
    try testing.expectEqual(diffConfig(.hard), DiffConfig{ .lives = 1, .bossHp = 28, .capsuleChance = 0.15 });
}

test "title screen changes difficulty and starts the game" {
    var g = Game.init(1);
    try testing.expectEqual(Phase.title, g.phase);
    g.update(0.016, .{ .moveDir = 1 });
    try testing.expectEqual(Difficulty.hard, g.difficulty);
    g.update(0.016, .{});
    g.update(0.016, .{ .moveDir = -1 });
    try testing.expectEqual(Difficulty.normal, g.difficulty);
    g.update(0.016, .{});
    g.update(0.016, .{ .action = true });
    try testing.expectEqual(Phase.playing, g.phase);
    try testing.expectEqual(@as(i32, 3), g.lives);
}

test "title menu: up/down walks the three rows (wrap), left/right changes the difficulty" {
    var g = Game.init(1);
    // default: difficulty row active, NORMAL selected
    try testing.expectEqual(@as(u8, 0), g.menuRow);
    try testing.expectEqual(Difficulty.normal, g.difficulty);

    // left/right changes difficulty, clamped at the hard end
    g.update(0.016, .{ .moveDir = 1 });
    try testing.expectEqual(Difficulty.hard, g.difficulty);
    g.update(0.016, .{});
    g.update(0.016, .{ .moveDir = 1 });
    try testing.expectEqual(Difficulty.hard, g.difficulty);
    g.update(0.016, .{});

    // down switches to the GAME START row; left/right does nothing there
    // (single-option confirm row)
    g.update(0.016, .{ .moveY = 1 });
    try testing.expectEqual(@as(u8, 1), g.menuRow);
    g.update(0.016, .{});
    g.update(0.016, .{ .moveDir = 1 });
    try testing.expectEqual(@as(u8, 1), g.menuRow);
    try testing.expectEqual(Phase.title, g.phase);
    g.update(0.016, .{});

    // down switches to STAGE SELECT, then wraps back to the difficulty row
    g.update(0.016, .{ .moveY = 1 });
    try testing.expectEqual(@as(u8, 2), g.menuRow);
    g.update(0.016, .{});
    g.update(0.016, .{ .moveY = 1 });
    try testing.expectEqual(@as(u8, 0), g.menuRow);
    g.update(0.016, .{});
    g.update(0.016, .{ .moveY = -1 });
    try testing.expectEqual(@as(u8, 2), g.menuRow);
}

test "menu repeat: holding a direction repeats the menu step after a delay" {
    var g = Game.init(1);
    g.update(0.016, .{ .moveY = 1 }); // step to the GAME START row
    try testing.expectEqual(@as(u8, 1), g.menuRow);
    // Held under the delay: no repeat fires.
    var i: usize = 0;
    while (i < 20) : (i += 1) g.update(0.016, .{ .moveY = 1 });
    try testing.expectEqual(@as(u8, 1), g.menuRow);
    // Past the delay: the first repeat lands on the STAGE SELECT row.
    while (i < 30) : (i += 1) g.update(0.016, .{ .moveY = 1 });
    try testing.expectEqual(@as(u8, 2), g.menuRow);
    // Releasing resets the timer: a fresh press steps once (wrapping to the
    // difficulty row), then repeats again after the delay.
    g.update(0.016, .{});
    g.update(0.016, .{ .moveY = 1 });
    try testing.expectEqual(@as(u8, 0), g.menuRow);
    i = 0;
    while (i < 20) : (i += 1) g.update(0.016, .{ .moveY = 1 });
    try testing.expectEqual(@as(u8, 0), g.menuRow);
    while (i < 30) : (i += 1) g.update(0.016, .{ .moveY = 1 });
    try testing.expectEqual(@as(u8, 1), g.menuRow);
}

test "stage select repeat: holding right walks the grid after a delay" {
    var g = Game.init(1);
    g.update(0.016, .{ .moveY = 1 }); // GAME START row
    g.update(0.016, .{});
    g.update(0.016, .{ .moveY = 1 }); // STAGE SELECT row
    g.update(0.016, .{});
    g.update(0.016, .{ .action = true }); // open stage select
    try testing.expectEqual(Phase.stageSelect, g.phase);
    g.update(0.016, .{ .moveDir = 1 });
    try testing.expectEqual(@as(usize, 1), g.stageCursor);
    var i: usize = 0;
    while (i < 20) : (i += 1) g.update(0.016, .{ .moveDir = 1 });
    try testing.expectEqual(@as(usize, 1), g.stageCursor); // under the delay
    while (i < 30) : (i += 1) g.update(0.016, .{ .moveDir = 1 });
    try testing.expectEqual(@as(usize, 2), g.stageCursor); // one repeat
}

test "confirm starts a fresh run at stage 1 from the GAME START row" {
    var g = Game.init(1);
    g.update(0.016, .{ .moveDir = 1 }); // difficulty row: hard (1 life)
    g.update(0.016, .{});
    g.update(0.016, .{ .moveY = 1 }); // GAME START row
    g.update(0.016, .{});
    g.update(0.016, .{ .action = true });
    try testing.expectEqual(Phase.playing, g.phase);
    try testing.expectEqual(@as(usize, 0), g.levelIndex);
    try testing.expectEqual(@as(i64, 0), g.score);
    try testing.expectEqual(@as(i32, 1), g.lives);
    try testing.expectEqual(Difficulty.hard, g.difficulty);
}

test "stage select: open, move the cursor, start at the cursor" {
    var g = Game.init(1);
    // STAGE SELECT row + action opens the stage-select screen
    g.update(0.016, .{ .moveY = 1 });
    g.update(0.016, .{});
    g.update(0.016, .{ .moveY = 1 });
    g.update(0.016, .{});
    g.update(0.016, .{ .action = true });
    try testing.expectEqual(Phase.stageSelect, g.phase);
    try testing.expectEqual(@as(usize, 0), g.stageCursor); // starts on the last pick

    // left/right walks the grid, clamped at both ends
    g.update(0.016, .{ .moveDir = 1 });
    try testing.expectEqual(@as(usize, 1), g.stageCursor);
    g.update(0.016, .{});
    g.update(0.016, .{ .moveDir = -1 });
    try testing.expectEqual(@as(usize, 0), g.stageCursor);
    g.update(0.016, .{});
    g.update(0.016, .{ .moveDir = -1 });
    try testing.expectEqual(@as(usize, 0), g.stageCursor); // clamped
    g.update(0.016, .{});
    var i: usize = 0;
    while (i < levels.LEVEL_COUNT) : (i += 1) {
        g.update(0.016, .{ .moveDir = 1 });
        g.update(0.016, .{});
    }
    try testing.expectEqual(@as(usize, levels.LEVEL_COUNT - 1), g.stageCursor); // clamped

    // up/down jumps a grid row (8 columns): 16 levels fill exactly two rows
    const last = levels.LEVEL_COUNT - 1;
    g.update(0.016, .{ .moveY = -1 });
    try testing.expectEqual(last - 8, g.stageCursor); // second row -> first
    g.update(0.016, .{});
    g.update(0.016, .{ .moveY = 1 });
    try testing.expectEqual(last, g.stageCursor); // back down to the last stage
    g.update(0.016, .{});

    // action starts a fresh run at the cursor
    g.update(0.016, .{ .action = true });
    try testing.expectEqual(Phase.playing, g.phase);
    try testing.expectEqual(levels.LEVEL_COUNT - 1, g.levelIndex);
    try testing.expectEqual(levels.LEVEL_COUNT - 1, g.stage);
    try testing.expectEqual(@as(i64, 0), g.score);
}

test "stage select: pause key and BACK return to the title without starting" {
    var g = Game.init(1);
    g.update(0.016, .{ .moveY = 1 }); // GAME START row
    g.update(0.016, .{});
    g.update(0.016, .{ .moveY = 1 }); // STAGE SELECT row
    g.update(0.016, .{});
    g.update(0.016, .{ .action = true }); // open
    try testing.expectEqual(Phase.stageSelect, g.phase);

    g.update(0.016, .{});
    g.update(0.016, .{ .pause = true });
    try testing.expectEqual(Phase.title, g.phase);

    // reopen and use the touch BACK button instead (the cursor stays on the
    // STAGE SELECT row after a return, so the action reopens directly)
    g.update(0.016, .{});
    g.update(0.016, .{ .action = true });
    try testing.expectEqual(Phase.stageSelect, g.phase);
    g.update(0.016, .{});
    g.update(0.016, .{ .stageBack = true });
    try testing.expectEqual(Phase.title, g.phase);
    try testing.expectEqual(@as(usize, 0), g.stage); // nothing started
}

test "stage selection persists across title visits" {
    var g = Game.init(1);
    g.update(0.016, .{ .moveY = 1 }); // GAME START row
    g.update(0.016, .{});
    g.update(0.016, .{ .moveY = 1 }); // STAGE SELECT row
    g.update(0.016, .{});
    g.update(0.016, .{ .action = true }); // open stage select
    g.update(0.016, .{});
    g.update(0.016, .{ .moveDir = 1 }); // cursor to stage 2
    g.update(0.016, .{});
    g.update(0.016, .{ .action = true }); // start at stage 2
    try testing.expectEqual(Phase.playing, g.phase);
    try testing.expectEqual(@as(usize, 1), g.levelIndex);

    // lose everything to reach game over, then back to the title
    g.lives = 1;
    putBall(&g, 400, 620, 0, 200);
    g.update(0.016, .{});
    try testing.expectEqual(Phase.gameOver, g.phase);
    g.update(0.016, .{ .action = true });
    g.update(0.016, .{});
    try testing.expectEqual(Phase.title, g.phase);
    try testing.expectEqual(@as(usize, 1), g.stage); // pick survived
    // reopening lands the cursor on the remembered pick (the title cursor
    // stayed on the STAGE SELECT row)
    g.update(0.016, .{ .action = true });
    try testing.expectEqual(Phase.stageSelect, g.phase);
    try testing.expectEqual(@as(usize, 1), g.stageCursor);
}

test "menu changes emit menuMove sfx events" {
    var g = Game.init(1);
    g.eventCount = 0;
    g.update(0.016, .{ .moveDir = 1 }); // difficulty change
    try testing.expect(hasEvent(&g, .menuMove));
    g.update(0.016, .{});
    g.eventCount = 0;
    g.update(0.016, .{ .moveY = 1 }); // row switch
    try testing.expect(hasEvent(&g, .menuMove));
    g.update(0.016, .{});
    g.eventCount = 0;
    g.update(0.016, .{ .moveY = 1 }); // row switch to STAGE SELECT
    try testing.expect(hasEvent(&g, .menuMove));
    g.update(0.016, .{});
    g.eventCount = 0;
    g.update(0.016, .{ .action = true }); // open stage select
    try testing.expect(hasEvent(&g, .menuMove));
    g.update(0.016, .{});
    g.eventCount = 0;
    g.update(0.016, .{ .moveDir = 1 }); // cursor move
    try testing.expect(hasEvent(&g, .menuMove));
    g.update(0.016, .{});

    // a clamped cursor move at the end emits nothing
    g.stageCursor = levels.LEVEL_COUNT - 1;
    g.eventCount = 0;
    g.update(0.016, .{ .moveDir = 1 }); // already at the last stage
    try testing.expect(!hasEvent(&g, .menuMove));
}

test "starting a level spawns one stuck ball" {
    var g = startedGame(1, .normal);
    try testing.expectEqual(Phase.playing, g.phase);
    try testing.expectEqual(@as(usize, 1), g.ballCount);
    try testing.expect(g.balls[0].stuck);
    try testing.expectApproxEqAbs(@as(f32, PaddleW), g.paddleRect().w, 0.01);
}

test "launch sends the ball upward at base speed" {
    var g = startedGame(1, .normal);
    g.update(0.016, .{}); // release the action edge from the title confirm
    g.eventCount = 0;
    g.update(0.016, .{ .action = true });
    const b = g.balls[0];
    try testing.expect(!b.stuck);
    try testing.expect(b.vel.y < 0);
    try testing.expectApproxEqAbs(BaseBallSpeed, speed(b.vel), 1.0);
    try testing.expect(hasEvent(&g, .launched));
}

test "paddle moves and clamps to the world" {
    var g = startedGame(1, .normal);
    var i: usize = 0;
    while (i < 60) : (i += 1) g.update(0.016, .{ .moveDir = 1 });
    try testing.expect(g.paddleX + PaddleW <= WorldW + 0.01);
    i = 0;
    while (i < 120) : (i += 1) g.update(0.016, .{ .moveDir = -1 });
    try testing.expect(g.paddleX >= -0.01);
}

test "touch title: selectDifficulty picks the difficulty directly" {
    var g = Game.init(1);
    try testing.expectEqual(Difficulty.normal, g.difficulty);
    g.update(0.016, .{ .selectDifficulty = 2 });
    try testing.expectEqual(Difficulty.hard, g.difficulty);
    try testing.expect(hasEvent(&g, .menuMove));
    // Out-of-range index is ignored (no panic, no change).
    g.eventCount = 0;
    g.update(0.016, .{ .selectDifficulty = 9 });
    try testing.expectEqual(Difficulty.hard, g.difficulty);
    try testing.expect(!hasEvent(&g, .menuMove));
}

test "touch stage select: tapping a grid tile starts right there" {
    var g = Game.init(1);
    g.update(0.016, .{ .openStageMenu = true }); // touch: tap the STAGE tile
    try testing.expectEqual(Phase.stageSelect, g.phase);
    g.update(0.016, .{ .selectStage = 3 });
    try testing.expectEqual(Phase.playing, g.phase);
    try testing.expectEqual(@as(usize, 3), g.levelIndex);
    try testing.expectEqual(@as(usize, 3), g.stage);
    try testing.expectEqual(@as(usize, 3), g.stageCursor);
    // Beyond the last level: ignored, still on the select screen.
    g.phase = .stageSelect;
    g.update(0.016, .{});
    g.update(0.016, .{ .selectStage = 99 });
    try testing.expectEqual(Phase.stageSelect, g.phase);
    try testing.expectEqual(@as(usize, 3), g.stage);
}

test "touch pause: pickPause 0 resumes, 1 quits to title" {
    var g = startedGame(1, .normal);
    g.phase = .paused;
    g.score = 500;
    g.highScore = 0;
    g.update(0.016, .{ .pickPause = 0 });
    try testing.expectEqual(Phase.playing, g.phase);

    g.phase = .paused;
    g.score = 900;
    g.highScore = 100;
    g.update(0.016, .{ .pickPause = 1 });
    try testing.expectEqual(Phase.title, g.phase);
    try testing.expectEqual(@as(i64, 900), g.highScore); // quit banks the score
}

test "ball bounces off the paddle and resets combo" {
    var g = startedGame(1, .normal);
    g.combo = 5;
    g.eventCount = 0;
    putBall(&g, 400, 545, 0, 200);
    var i: usize = 0;
    while (i < 10 and !hasEvent(&g, .paddleBounce)) : (i += 1) {
        g.update(0.016, .{});
    }
    try testing.expect(hasEvent(&g, .paddleBounce));
    try testing.expect(g.balls[0].vel.y < 0);
    try testing.expectEqual(@as(u8, 0), g.combo);
}

test "ball does not tunnel through the paddle on a slow frame" {
    var g = startedGame(1, .normal);
    g.eventCount = 0;
    // 1 px above the paddle's 28 px catch band (the ball centre must reach
    // y=553 to touch): one 30 px step (600 px/s at the 1/20 s dt cap) lands
    // at y=582, past the band; the midpoint test must catch it.
    putBall(&g, 400, 552, 0, 600);
    g.update(0.05, .{});
    try testing.expect(hasEvent(&g, .paddleBounce));
    try testing.expect(g.balls[0].vel.y < 0);
}

test "wall bounce emits an event" {
    var g = startedGame(1, .normal);
    g.eventCount = 0;
    putBall(&g, 10, 300, -200, 0);
    g.update(0.016, .{});
    try testing.expect(hasEvent(&g, .wallBounce));
    try testing.expect(g.balls[0].vel.x > 0);
}

test "destroying a brick scores 50 and emits an event" {
    var g = startedGame(1, .normal);
    g.startLevel(3); // boss level: no level bricks, clean slate
    g.eventCount = 0;
    putBrick(&g, 0, .standard, 7, 3);
    putBall(&g, 400, 200, 0, -300);
    g.update(0.016, .{});
    try testing.expect(!g.bricks[0].alive);
    try testing.expectEqual(@as(i64, 50), g.score);
    try testing.expect(hasEvent(&g, .{ .brickDestroyed = .standard }));
}

test "combo multiplies consecutive brick kills" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    putBrick(&g, 0, .standard, 7, 3);
    putBrick(&g, 1, .standard, 7, 4);
    putBall(&g, 400, 210, 0, -300); // hits row-4 brick first, then reposition for row 3
    g.update(0.016, .{});
    try testing.expect(!g.bricks[1].alive);
    try testing.expectEqual(@as(i64, 50), g.score);
    // second kill without paddle contact -> x2
    putBall(&g, 400, 200, 0, -300);
    g.update(0.016, .{});
    try testing.expect(!g.bricks[0].alive);
    try testing.expectEqual(@as(i64, 150), g.score);
}

test "scoreForBrick applies combo cap and per-kind points" {
    try testing.expectEqual(@as(i64, 50), Game.scoreForBrick(.standard, 1));
    try testing.expectEqual(@as(i64, 150), Game.scoreForBrick(.standard, 3));
    try testing.expectEqual(@as(i64, 400), Game.scoreForBrick(.standard, 20)); // capped at x8
    try testing.expectEqual(@as(i64, 100), Game.scoreForBrick(.tough, 1));
    try testing.expectEqual(@as(i64, 300), Game.scoreForBrick(.explosive, 2));
}

test "tough brick cracks then breaks for 100" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.eventCount = 0;
    putBrick(&g, 0, .tough, 7, 3);
    putBall(&g, 400, 200, 0, -300);
    g.update(0.016, .{});
    try testing.expect(g.bricks[0].alive);
    try testing.expectEqual(@as(u8, 1), g.bricks[0].hp);
    try testing.expect(hasEvent(&g, .brickCracked));
    try testing.expectEqual(@as(i64, 0), g.score);
    putBall(&g, 400, 200, 0, -300);
    g.update(0.016, .{});
    try testing.expect(!g.bricks[0].alive);
    try testing.expectEqual(@as(i64, 100), g.score);
}

test "steel brick bounces, scores nothing, and survives" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.eventCount = 0;
    putBrick(&g, 0, .steel, 7, 3);
    putBall(&g, 400, 200, 0, -300);
    g.update(0.016, .{});
    try testing.expect(g.bricks[0].alive);
    try testing.expectEqual(@as(i64, 0), g.score);
    try testing.expect(hasEvent(&g, .steelBounce));
    try testing.expectEqual(@as(u8, 0), g.combo);
}

test "steel bricks do not block the stage clear check" {
    var g = startedGame(1, .normal);
    // Append one steel brick to level 1, then destroy everything else.
    putBrick(&g, g.brickCount, .steel, 14, 7);
    const steelIdx = g.brickCount - 1;
    for (g.bricks[0..steelIdx]) |*b| b.alive = false;
    g.update(0.016, .{});
    try testing.expectEqual(Phase.levelClear, g.phase);
    try testing.expect(g.bricks[steelIdx].alive); // steel survives, level still clears
}

test "explosive destroys non-steel neighbors and spares steel" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    // explosive at (7,3); steel at neighbor (6,4); standards elsewhere around
    putBrick(&g, 0, .explosive, 7, 3);
    putBrick(&g, 1, .standard, 6, 2);
    putBrick(&g, 2, .standard, 7, 2);
    putBrick(&g, 3, .standard, 8, 2);
    putBrick(&g, 4, .standard, 6, 3);
    putBrick(&g, 5, .standard, 8, 3);
    putBrick(&g, 6, .steel, 6, 4);
    putBrick(&g, 7, .standard, 7, 4);
    putBrick(&g, 8, .standard, 8, 4);
    putBall(&g, 400, 200, 0, -300);
    g.update(0.016, .{});
    try testing.expect(!g.bricks[0].alive); // explosive gone
    for (1..9) |i| {
        if (i == 6) continue; // steel at index 6 survives
        try testing.expect(!g.bricks[i].alive);
    }
    try testing.expect(g.bricks[6].alive);
}

test "every paddle hit adds PaddleKick to the ball's speed, capped" {
    var g = startedGame(1, .normal);
    g.eventCount = 0;
    putBall(&g, 400, 545, 0, 200); // a rally ball dropping onto the paddle
    var i: usize = 0;
    while (i < 10 and !hasEvent(&g, .paddleBounce)) : (i += 1) {
        g.update(0.016, .{});
    }
    try testing.expect(hasEvent(&g, .paddleBounce));
    try testing.expectApproxEqAbs(@as(f32, 200 + PaddleKick), speed(g.balls[0].vel), 0.5);

    // near the cap the kick is clamped, never overshooting
    var g2 = startedGame(1, .normal);
    g2.eventCount = 0;
    putBall(&g2, 400, 545, 0, 595); // 595 + 10 would overshoot the cap
    var j: usize = 0;
    while (j < 10 and !hasEvent(&g2, .paddleBounce)) : (j += 1) {
        g2.update(0.016, .{});
    }
    try testing.expect(hasEvent(&g2, .paddleBounce));
    try testing.expectApproxEqAbs(BallSpeedCap, speed(g2.balls[0].vel), 0.5);
}

test "capsule catch applies its effect and emits an event" {
    var g = startedGame(1, .normal);
    g.eventCount = 0;
    give(&g, .expand);
    g.update(0.016, .{});
    try testing.expectEqual(PaddleTier.enlarge, g.paddleTier);
    try testing.expectApproxEqAbs(@as(f32, EffectDuration), g.paddleSizeTimer, 0.01);
    try testing.expectApproxEqAbs(@as(f32, PaddleWExpanded), g.paddleRect().w, 0.01);
    try testing.expect(hasEvent(&g, .{ .capsuleCaught = .expand }));
}

test "expand refreshes instead of stacking" {
    var g = startedGame(1, .normal);
    g.paddleTier = .enlarge;
    g.paddleSizeTimer = 2;
    give(&g, .expand);
    g.update(0.016, .{});
    try testing.expectEqual(PaddleTier.enlarge, g.paddleTier);
    try testing.expectApproxEqAbs(@as(f32, EffectDuration), g.paddleSizeTimer, 0.01);
}

test "slow runs the ball at eighty percent speed" {
    var fast = startedGame(7, .normal);
    fast.startLevel(3);
    putBall(&fast, 100, 500, 0, -300);
    var slow = startedGame(7, .normal);
    slow.startLevel(3);
    slow.slowTimer = EffectDuration;
    putBall(&slow, 100, 500, 0, -300);

    var i: usize = 0;
    while (i < 30) : (i += 1) {
        fast.update(0.016, .{});
        slow.update(0.016, .{});
    }
    const fastDist = 500 - fast.balls[0].pos.y;
    const slowDist = 500 - slow.balls[0].pos.y;
    try testing.expectApproxEqAbs(@as(f32, 0.8), slowDist / fastDist, 0.1);
}

test "laser and sticky cancel each other" {
    var g = startedGame(1, .normal);
    g.stickyTimer = 5;
    give(&g, .laser);
    g.update(0.016, .{});
    try testing.expectEqual(@as(f32, 0), g.stickyTimer);
    try testing.expect(g.laserTimer > 0);

    g.laserTimer = 5;
    give(&g, .sticky);
    g.update(0.016, .{});
    try testing.expectApproxEqAbs(@as(f32, StickyDuration), g.stickyTimer, 0.001);
    try testing.expectEqual(@as(f32, 0), g.laserTimer);
}

test "multiball splits to three and caps at six" {
    var g = startedGame(1, .normal);
    putBall(&g, 400, 300, 0, -300);
    g.ballCount = 1;
    give(&g, .multiball);
    g.update(0.016, .{});
    try testing.expectEqual(@as(usize, 3), g.ballCount);

    var g2 = startedGame(1, .normal);
    g2.startLevel(3);
    // initialize every ball: balls[] past ballCount is undefined memory and
    // garbage velocities made stepBall panic on some seeds.
    for (0..5) |i| {
        g2.balls[i] = .{
            .pos = .init(100 + @as(f32, @floatFromInt(i)) * 80, 300),
            .vel = .init(0, -300),
            .radius = BallRadius,
            .stuck = false,
        };
    }
    g2.ballCount = 5;
    give(&g2, .multiball);
    g2.update(0.016, .{});
    try testing.expectEqual(@as(usize, 6), g2.ballCount);
}

test "life capsule adds a life" {
    var g = startedGame(1, .normal);
    const before = g.lives;
    give(&g, .life);
    g.update(0.016, .{});
    try testing.expectEqual(before + 1, g.lives);
}

test "fireball capsule starts the 5s effect and re-pickup refreshes it" {
    var g = startedGame(1, .normal);
    g.eventCount = 0;
    give(&g, .fireball);
    g.update(0.016, .{});
    try testing.expect(hasEvent(&g, .{ .capsuleCaught = .fireball }));
    try testing.expectEqual(@as(f32, FireballDuration), g.fireballTimer);

    // re-pickup refreshes the timer instead of stacking
    g.fireballTimer = 3;
    give(&g, .fireball);
    g.update(0.016, .{});
    try testing.expectEqual(@as(f32, FireballDuration), g.fireballTimer);
}

test "fireball pierces a non-steel brick: destroyed, ball keeps flying" {
    var g = startedGame(1, .normal);
    g.startLevel(3); // clean slate: boss only
    g.eventCount = 0;
    g.fireballTimer = FireballDuration;
    putBrick(&g, 0, .standard, 0, 3); // x 25..75, y 174..198 — clear of the boss
    putBall(&g, 50, 240, 0, -300); // straight up through the brick
    var i: usize = 0;
    while (i < 30 and g.bricks[0].alive) : (i += 1) g.update(0.016, .{});
    try testing.expect(!g.bricks[0].alive);
    try testing.expect(hasEvent(&g, .fireballPierce));
    // the ball kept climbing through the brick instead of bouncing back
    const y0 = g.balls[0].pos.y;
    g.update(0.016, .{});
    g.update(0.016, .{});
    try testing.expect(g.balls[0].vel.y < 0);
    try testing.expect(g.balls[0].pos.y < y0 - 9); // ~2 frames of travel, no bounce
    try testing.expect(g.balls[0].pos.y < 198); // past the brick's bottom edge
}

test "fireball destroys a tough brick in one hit" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.fireballTimer = FireballDuration;
    putBrick(&g, 0, .tough, 0, 3); // hp 2: a normal ball needs two hits
    putBall(&g, 50, 240, 0, -300);
    var i: usize = 0;
    while (i < 30 and g.bricks[0].alive) : (i += 1) g.update(0.016, .{});
    try testing.expect(!g.bricks[0].alive);
}

test "fireball does not pierce steel: the ball bounces off" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.eventCount = 0;
    g.fireballTimer = FireballDuration;
    putBrick(&g, 0, .steel, 0, 3);
    putBall(&g, 50, 240, 0, -300);
    var i: usize = 0;
    while (i < 30 and !hasEvent(&g, .steelBounce)) : (i += 1) g.update(0.016, .{});
    try testing.expect(hasEvent(&g, .steelBounce));
    try testing.expect(g.bricks[0].alive); // steel is never destroyed
    try testing.expect(g.balls[0].vel.y > 0); // bounced back down
}

test "fireball never pierces a bumper: the ball always bounces" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.eventCount = 0;
    g.fireballTimer = FireballDuration;
    putBrick(&g, 0, .bumper, 7, 3); // circle center (400,186), radius 20
    putBall(&g, 400, 240, 0, -300);
    var i: usize = 0;
    while (i < 60 and !hasEventTag(&g, .bumperBounce)) : (i += 1) g.update(0.016, .{});
    try testing.expect(hasEventTag(&g, .bumperBounce));
    try testing.expect(g.bricks[0].alive); // bumpers are never destroyed
    try testing.expect(g.balls[0].vel.y > 0); // bounced back down
}

test "fireball deals double damage to the boss and still bounces" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.boss.hp = 30;
    g.fireballTimer = FireballDuration;
    putBall(&g, 400, 200, 0, -300); // straight up into the boss
    var i: usize = 0;
    while (i < 60 and !hasEventTag(&g, .bossHit)) : (i += 1) g.update(0.016, .{});
    try testing.expect(hasEventTag(&g, .bossHit));
    try testing.expectEqual(@as(i32, 28), g.boss.hp); // 2x damage
    try testing.expect(g.balls[0].vel.y > 0); // the ball bounced off the boss
}

test "chaos does not nudge the ball on a fireball pierce: a pierce is not a bounce" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.fireballTimer = FireballDuration;
    g.chaosTimer = EffectDuration;
    putBrick(&g, 0, .standard, 0, 3); // x 25..75, y 174..198 — clear of the boss
    putBall(&g, 50, 240, 0, -300); // straight up through the brick
    g.eventCount = 0;
    var i: usize = 0;
    while (i < 30 and g.bricks[0].alive) : (i += 1) g.update(0.016, .{});
    try testing.expect(!g.bricks[0].alive);
    try testing.expect(hasEvent(&g, .fireballPierce));
    // The ball flew straight through: a pierce is not a bounce, so chaos must
    // not have nudged the angle. The ball is still travelling straight up.
    const b = g.balls[0];
    try testing.expectApproxEqAbs(@as(f32, 0), b.vel.x, 0.5);
    try testing.expect(b.vel.y < 0);
}

test "fireball timer decays to zero and the pitch hook restores 1.0" {
    var g = startedGame(1, .normal);
    g.fireballTimer = 0.01;
    g.update(0.016, .{});
    try testing.expectEqual(@as(f32, 0), g.fireballTimer);
    try testing.expectEqual(@as(f32, 1.0), musicPitchFor(g.fireballTimer));
}

test "music pitch hook: 1.25 while the fireball is active, 1.0 otherwise" {
    try testing.expectEqual(@as(f32, 1.0), musicPitchFor(0));
    try testing.expectEqual(@as(f32, FireballMusicPitch), musicPitchFor(FireballDuration));
    try testing.expectEqual(@as(f32, 1.25), FireballMusicPitch);
}

test "reaching 8x combo grants the fireball exactly once per reaching" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.eventCount = 0;

    // destroy bricks until the combo hits the cap
    var i: usize = 0;
    while (g.combo < ComboCap and i < 20) : (i += 1) {
        g.capsuleCount = 0;
        putBrick(&g, 0, .standard, 0, 0);
        g.destroyBrick(0);
    }
    try testing.expectEqual(@as(u8, ComboCap), g.combo);
    try testing.expectEqual(@as(f32, FireballDuration), g.fireballTimer);
    var fires: usize = 0;
    for (g.events[0..g.eventCount]) |ev| {
        if (std.meta.activeTag(ev) == .fireballReady) fires += 1;
    }
    try testing.expectEqual(@as(usize, 1), fires);

    // the combo sits at the cap: further destructions do not re-trigger
    g.eventCount = 0;
    i = 0;
    while (i < 5) : (i += 1) {
        g.capsuleCount = 0;
        putBrick(&g, 0, .standard, 0, 0);
        g.destroyBrick(0);
    }
    try testing.expectEqual(@as(u8, ComboCap), g.combo);
    try testing.expect(!hasEvent(&g, .fireballReady));

    // a paddle bounce drops the combo; reaching the cap again fires once more
    putBall(&g, 400, PaddleY - BallRadius - 3, 0, 300); // falling onto the paddle
    g.update(0.016, .{});
    try testing.expectEqual(@as(u8, 0), g.combo);
    g.eventCount = 0;
    i = 0;
    while (g.combo < ComboCap and i < 20) : (i += 1) {
        g.capsuleCount = 0;
        putBrick(&g, 0, .standard, 0, 0);
        g.destroyBrick(0);
    }
    try testing.expectEqual(@as(u8, ComboCap), g.combo);
    fires = 0;
    for (g.events[0..g.eventCount]) |ev| {
        if (std.meta.activeTag(ev) == .fireballReady) fires += 1;
    }
    try testing.expectEqual(@as(usize, 1), fires);
}

test "inverted curse mirrors paddle input and expires" {
    var g = startedGame(1, .normal);
    g.invertedTimer = 5;
    const x0 = g.paddleX;
    g.update(0.016, .{ .moveDir = 1 });
    try testing.expect(g.paddleX < x0); // mirrored: right input moves left

    // expiry restores normal controls
    g.invertedTimer = 0.01;
    g.update(0.016, .{});
    try testing.expectEqual(@as(f32, 0), g.invertedTimer);
    const x1 = g.paddleX;
    g.update(0.016, .{ .moveDir = 1 });
    try testing.expect(g.paddleX > x1);
}

test "overdrive curse speeds the ball up twenty-five percent and expires" {
    var fast = startedGame(7, .normal);
    fast.startLevel(3);
    putBall(&fast, 100, 500, 0, -300);
    var od = startedGame(7, .normal);
    od.startLevel(3);
    od.overdriveTimer = EffectDuration;
    putBall(&od, 100, 500, 0, -300);

    var i: usize = 0;
    while (i < 30) : (i += 1) {
        fast.update(0.016, .{});
        od.update(0.016, .{});
    }
    const fastDist = 500 - fast.balls[0].pos.y;
    const odDist = 500 - od.balls[0].pos.y;
    try testing.expectApproxEqAbs(@as(f32, 1.25), odDist / fastDist, 0.05);

    // expiry restores the normal speed
    od.overdriveTimer = 0.01;
    od.update(0.016, .{});
    try testing.expectEqual(@as(f32, 0), od.overdriveTimer);
    const y0 = od.balls[0].pos.y;
    od.update(0.016, .{});
    od.update(0.016, .{});
    try testing.expectApproxEqAbs(@as(f32, 300 * 0.032), y0 - od.balls[0].pos.y, 1.0);
}

test "chaos curse: paddle bounces always exit upward with minimum vertical" {
    // property-style: many seeds and hit offsets, the post-bounce velocity is
    // always upward and never flatter than the minimum vertical component.
    var seed: u64 = 0;
    while (seed < 300) : (seed += 1) {
        var g = startedGame(seed, .normal);
        g.chaosTimer = EffectDuration;
        const pr = g.paddleRect();
        const offset: f32 = @as(f32, @floatFromInt(seed % 41)) / 20.0 - 1.0; // -1..1
        const hx = pr.x + pr.w / 2 + offset * (pr.w / 2);
        putBall(&g, hx, PaddleY - BallRadius - 3, 0, 300); // falling onto the paddle
        g.update(0.016, .{});
        const b = g.balls[0];
        try testing.expect(b.vel.y < 0);
        const s = @sqrt(b.vel.x * b.vel.x + b.vel.y * b.vel.y);
        try testing.expectApproxEqAbs(@as(f32, 300) + PaddleKick, s, 0.5);
        try testing.expect(@abs(b.vel.y) >= physics.MinVerticalFrac * s - 0.5);
    }
}

test "gamble re-roll can select gamble again and covers the full table" {
    // boss level: no bricks to clear, and a fat boss HP so the fight cannot
    // end mid-test. Plenty of lives: balls may be lost while cursors run.
    var g = startedGame(42, .normal);
    g.startLevel(3);
    g.lives = 1000;
    g.boss.hp = 10000;
    g.boss.maxHp = 10000;

    var seen: [12]bool = undefined;
    @memset(&seen, false);
    var i: usize = 0;
    while (i < 600) : (i += 1) {
        give(&g, .gamble);
        g.update(0.016, .{});
        for (g.events[0..g.eventCount]) |ev| {
            switch (ev) {
                .capsuleCaught => |p| seen[@backingInt(p)] = true,
                else => {},
            }
        }
        g.eventCount = 0;
    }
    // every one of the 12 kinds turned up at least once (re-roll chains
    // included: a gamble that lands on gamble applies both)
    for (seen) |s| try testing.expect(s);
}

test "level 1 drop pool holds only the six good kinds" {
    // the pool contract itself
    try testing.expectEqual(@as(usize, 6), l1CapsulePool.len);
    for (l1CapsulePool) |k| {
        try testing.expect(k != .inverted);
        try testing.expect(k != .overdrive);
        try testing.expect(k != .paddleShrink);
        try testing.expect(k != .chaos);
        try testing.expect(k != .gamble);
        try testing.expect(k != .fireball);
    }
    // the general pool: the full roster — fireball included
    try testing.expectEqual(@as(usize, 12), capsulePool.len);
    var hasGamble = false;
    var hasFireball = false;
    for (capsulePool) |k| {
        if (k == .gamble) hasGamble = true;
        if (k == .fireball) hasFireball = true;
    }
    try testing.expect(hasGamble);
    try testing.expect(hasFireball);

    // behaviourally: real L1 drops never include a curse, gamble or fireball
    var g = startedGame(5, .easy);
    var seen: [12]bool = undefined;
    @memset(&seen, false);
    var drops: usize = 0;
    var i: usize = 0;
    while (drops < 40 and i < 5000) : (i += 1) {
        g.capsuleCount = 0;
        putBrick(&g, 0, .standard, 0, 0);
        g.destroyBrick(0);
        if (g.capsuleCount > 0) {
            seen[@backingInt(g.capsules[0].kind)] = true;
            drops += 1;
        }
    }
    try testing.expectEqual(@as(usize, 40), drops);
    for (l1CapsulePool) |k| try testing.expect(seen[@backingInt(k)]);
    try testing.expect(!seen[@backingInt(PowerUp.inverted)]);
    try testing.expect(!seen[@backingInt(PowerUp.overdrive)]);
    try testing.expect(!seen[@backingInt(PowerUp.paddleShrink)]);
    try testing.expect(!seen[@backingInt(PowerUp.chaos)]);
    try testing.expect(!seen[@backingInt(PowerUp.gamble)]);
    try testing.expect(!seen[@backingInt(PowerUp.fireball)]);
}

test "laser autofires on a 0.4s cooldown without input" {
    var g = startedGame(1, .normal);
    g.update(0.016, .{});
    try testing.expectEqual(@as(usize, 0), g.laserCount); // no laser, no shots
    give(&g, .laser);
    g.update(0.016, .{}); // catch capsule
    g.eventCount = 0;
    g.update(0.016, .{}); // no input at all: autofire
    try testing.expect(g.laserCount >= 1);
    try testing.expectApproxEqAbs(@as(f32, LaserCooldown), g.laserCooldown, 0.01);
    try testing.expect(hasEvent(&g, .laserFire));

    // the next shot arrives on cooldown, still without input
    g.eventCount = 0;
    var i: usize = 0;
    while (i < 32) : (i += 1) g.update(0.016, .{}); // 0.51s > 0.4s cooldown
    try testing.expect(hasEvent(&g, .laserFire));
}

test "laser destroys a brick on contact" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    putBrick(&g, 0, .standard, 7, 3); // column centered over the paddle
    give(&g, .laser);
    g.update(0.016, .{}); // catch; autofire takes over from here
    var i: usize = 0;
    while (i < 60 and g.bricks[0].alive) : (i += 1) g.update(0.016, .{});
    try testing.expect(!g.bricks[0].alive);
}

test "laser does not tunnel through a brick on a slow frame" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    putBrick(&g, 0, .standard, 7, 3); // row 3: y 174..198, x 375..425
    give(&g, .laser);
    g.update(0.016, .{}); // catch capsule
    g.update(0.016, .{}); // autofire spawns one laser
    try testing.expect(g.laserCount >= 1);
    // 2 px below the brick's bottom edge: one 30 px step (600 px/s at the
    // 1/20 s dt cap) would land at y=170 and miss; substeps must catch it.
    g.lasers[0].pos.y = 200;
    g.update(0.05, .{});
    try testing.expect(!g.bricks[0].alive);
}

test "sticky catches the ball and releases on action" {
    var g = startedGame(1, .normal);
    g.stickyTimer = StickyDuration;
    putBall(&g, 400, 545, 0, 200);
    var i: usize = 0;
    while (i < 10 and !g.balls[0].stuck) : (i += 1) g.update(0.016, .{});
    try testing.expect(g.balls[0].stuck);
    g.update(0.016, .{ .action = true });
    try testing.expect(!g.balls[0].stuck);
    try testing.expect(g.balls[0].vel.y < 0);
    // The catch zeroed the rally: the release relaunches at base speed.
    try testing.expectApproxEqAbs(BaseBallSpeed, speed(g.balls[0].vel), 0.5);
}

test "sticky expires and releases the held ball on its own" {
    var g = startedGame(1, .normal);
    g.stickyTimer = 0.15;
    putBall(&g, 400, 545, 0, 200);
    var i: usize = 0;
    while (i < 10 and !g.balls[0].stuck) : (i += 1) g.update(0.016, .{});
    try testing.expect(g.balls[0].stuck);
    // let the timer run out; the held ball must go without any input
    while (i < 30 and g.stickyTimer > 0) : (i += 1) g.update(0.016, .{});
    try testing.expectEqual(@as(f32, 0), g.stickyTimer);
    try testing.expect(!g.balls[0].stuck);
    try testing.expect(g.balls[0].vel.y < 0);
}

test "laser pickup releases the held ball" {
    var g = startedGame(1, .normal);
    g.stickyTimer = StickyDuration;
    try testing.expect(g.balls[0].stuck); // serve ball is held
    give(&g, .laser);
    g.update(0.016, .{});
    try testing.expectEqual(@as(f32, 0), g.stickyTimer);
    try testing.expect(!g.balls[0].stuck);
    try testing.expect(g.balls[0].vel.y < 0);
}

test "only one ball can be held while sticky" {
    var g = startedGame(1, .normal);
    g.stickyTimer = StickyDuration;
    // two balls fall onto the paddle on the same frame
    g.balls[0] = .{ .pos = .init(380, 545), .prevPos = .init(380, 545), .vel = .init(0, 200), .radius = BallRadius, .stuck = false };
    g.balls[1] = .{ .pos = .init(420, 545), .prevPos = .init(420, 545), .vel = .init(0, 200), .radius = BallRadius, .stuck = false };
    g.ballCount = 2;
    var i: usize = 0;
    while (i < 10 and !g.anyBallHeld()) : (i += 1) g.update(0.016, .{});
    var held: usize = 0;
    for (g.balls[0..g.ballCount]) |*b| {
        if (b.stuck) held += 1;
    }
    // the first ball takes the slot, the second bounces off normally
    try testing.expectEqual(@as(usize, 1), held);
}

test "multiball balls always spawn moving upward" {
    var g = startedGame(1, .normal);
    // source ball is falling fast
    putBall(&g, 400, 300, 0, 300);
    give(&g, .multiball);
    g.update(0.016, .{});
    try testing.expectEqual(@as(usize, 3), g.ballCount);
    try testing.expect(g.balls[1].vel.y < 0);
    try testing.expect(g.balls[2].vel.y < 0);
}

test "release fires in the last paddle direction" {
    var g = startedGame(1, .normal);
    // a fresh game from the title serves to the right by default
    try testing.expect(g.paddleDir > 0);

    // move the paddle left, then release: the ball follows the movement
    var i: usize = 0;
    while (i < 10) : (i += 1) g.update(0.016, .{ .moveDir = -1 });
    try testing.expect(g.paddleDir < 0);
    g.update(0.016, .{ .action = true });
    try testing.expect(!g.balls[0].stuck);
    try testing.expect(g.balls[0].vel.x < 0);
    try testing.expect(g.balls[0].vel.y < 0);
}

test "laser hitbox spans the bolt width" {
    var g = startedGame(1, .normal);
    g.startLevel(3); // boss level: no level bricks, clean slate
    putBrick(&g, 0, .standard, 7, 3); // x 375..425, y 174..198
    putBrick(&g, 1, .standard, 0, 0); // dummy: keeps the level from clearing
    putBrick(&g, 2, .standard, 7, 2); // x 375..425, y 146..170

    // bolt 2 px left of the brick's left edge: inside the 3 px half-width
    g.lasers[0] = .{ .pos = .init(373, 205) };
    g.laserCount = 1;
    g.update(0.016, .{});
    try testing.expect(!g.bricks[0].alive);

    // bolt 4 px left of the edge: outside the span, no hit
    g.lasers[0] = .{ .pos = .init(371, 175) };
    g.laserCount = 1;
    g.update(0.016, .{});
    try testing.expect(g.bricks[2].alive);
}

test "losing the last ball costs a life and clears effects" {
    var g = startedGame(1, .normal);
    g.paddleTier = .enlarge;
    g.paddleSizeTimer = 5;
    g.laserTimer = 5;
    g.stickyTimer = 5;
    g.invertedTimer = 5;
    g.overdriveTimer = 5;
    g.chaosTimer = 5;
    g.fireballTimer = 5;
    g.eventCount = 0;
    putBall(&g, 400, 620, 0, 200);
    g.update(0.016, .{});
    try testing.expectEqual(@as(i32, 2), g.lives);
    try testing.expectEqual(@as(usize, 1), g.ballCount);
    try testing.expect(g.balls[0].stuck);
    try testing.expectEqual(PaddleTier.normal, g.paddleTier);
    try testing.expectEqual(@as(f32, 0), g.paddleSizeTimer);
    try testing.expectEqual(@as(f32, 0), g.laserTimer);
    try testing.expectEqual(@as(f32, 0), g.stickyTimer);
    try testing.expectEqual(@as(f32, 0), g.invertedTimer);
    try testing.expectEqual(@as(f32, 0), g.overdriveTimer);
    try testing.expectEqual(@as(f32, 0), g.chaosTimer);
    try testing.expectEqual(@as(f32, 0), g.fireballTimer);
    try testing.expect(hasEvent(&g, .ballLost));
}

test "zero lives ends the game and records the high score" {
    var g = startedGame(1, .normal);
    g.lives = 1;
    g.score = 999;
    g.eventCount = 0;
    putBall(&g, 400, 620, 0, 200);
    g.update(0.016, .{});
    try testing.expectEqual(Phase.gameOver, g.phase);
    try testing.expectEqual(@as(i64, 999), g.highScore);
    try testing.expect(hasEvent(&g, .gameOver));
}

test "clearing all bricks ends the level with a time bonus" {
    var g = startedGame(1, .normal);
    g.eventCount = 0;
    for (g.bricks[0..g.brickCount]) |*b| b.alive = false;
    const before = g.score;
    g.update(0.016, .{});
    try testing.expectEqual(Phase.levelClear, g.phase);
    try testing.expect(hasEvent(&g, .levelClear));
    try testing.expect(g.lastTimeBonus > 0);
    try testing.expectEqual(before + PointsLevelClear + g.lastTimeBonus, g.score);
}

test "timeBonusFor matches spec" {
    try testing.expectEqual(@as(i64, 400), Game.timeBonusFor(40, 60));
    try testing.expectEqual(@as(i64, 200), Game.timeBonusFor(50, 60));
    try testing.expectEqual(@as(i64, 0), Game.timeBonusFor(70, 60));
    try testing.expectEqual(@as(i64, 0), Game.timeBonusFor(59.5, 60));
}

test "pause freezes the game" {
    var g = startedGame(1, .normal);
    g.update(0.016, .{ .pause = true });
    try testing.expectEqual(Phase.paused, g.phase);
    const t = g.levelTime;
    g.update(0.5, .{});
    try testing.expectEqual(t, g.levelTime);
    g.update(0.016, .{});
    g.update(0.016, .{ .pause = true });
    try testing.expectEqual(Phase.playing, g.phase);
}

test "pause menu: action on continue resumes" {
    var g = startedGame(1, .normal);
    g.update(0.016, .{ .pause = true });
    try testing.expectEqual(Phase.paused, g.phase);
    g.update(0.016, .{});
    g.update(0.016, .{ .action = true });
    try testing.expectEqual(Phase.playing, g.phase);
}

test "pause menu: quit returns to title and commits the high score" {
    var g = startedGame(1, .normal);
    g.score = 1234;
    g.update(0.016, .{ .pause = true });
    g.update(0.016, .{});
    g.eventCount = 0;
    g.update(0.016, .{ .moveY = 1 }); // move the cursor down to QUIT
    try testing.expectEqual(@as(u8, 1), g.pauseMenuIndex);
    try testing.expect(hasEvent(&g, .menuMove));
    g.update(0.016, .{});
    g.update(0.016, .{ .action = true });
    try testing.expectEqual(Phase.title, g.phase);
    try testing.expectEqual(@as(i64, 1234), g.highScore);
}

test "pause menu: pause edge resumes even with quit highlighted; index resets" {
    var g = startedGame(1, .normal);
    g.update(0.016, .{ .pause = true });
    g.update(0.016, .{});
    g.update(0.016, .{ .moveY = 1 });
    g.update(0.016, .{});
    try testing.expectEqual(@as(u8, 1), g.pauseMenuIndex);
    g.update(0.016, .{ .pause = true });
    try testing.expectEqual(Phase.playing, g.phase);
    g.update(0.016, .{});
    g.update(0.016, .{ .pause = true }); // pause again
    try testing.expectEqual(Phase.paused, g.phase);
    try testing.expectEqual(@as(u8, 0), g.pauseMenuIndex); // back on CONTINUE
}

test "boss activates on level four with difficulty hp" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    try testing.expect(g.boss.active);
    try testing.expectEqual(@as(u8, 1), g.boss.fight); // the first boss is the teaching fight
    try testing.expectEqual(diffConfig(.normal).bossHp, g.boss.hp);
    try testing.expectEqual(diffConfig(.normal).bossHp, g.boss.maxHp);
}

test "ball damages the boss with a hit cooldown" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.boss.hp = 2; // decoupled from the difficulty hp tuning
    g.eventCount = 0;
    putBall(&g, 400, 140, 0, -300);
    var i: usize = 0;
    while (i < 10 and g.boss.hp == 2) : (i += 1) g.update(0.016, .{});
    try testing.expectEqual(@as(i32, 1), g.boss.hp);
    try testing.expect(g.boss.hitCooldown > 0);
    try testing.expect(hasEvent(&g, .bossHit));
    try testing.expect(g.balls[0].vel.y > 0); // knocked back down
    // immediate second contact: cooldown blocks damage
    putBall(&g, 400, 126, 0, -300);
    g.update(0.016, .{});
    try testing.expectEqual(@as(i32, 1), g.boss.hp);
}

test "boss enters phase two at half health" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.boss.hp = 15;
    g.boss.maxHp = 30; // decoupled from the difficulty hp tuning
    g.eventCount = 0;
    g.update(0.016, .{});
    try testing.expectEqual(@as(u8, 2), g.boss.phase);
    try testing.expect(hasEvent(&g, .bossPhase));
    try testing.expectEqual(@as(i64, PointsPhaseBonus), g.score); // phase bonus per spec
}

test "boss fire emits bossShot event" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.eventCount = 0;
    g.boss.fireTimer = 0.01;
    g.update(0.016, .{});
    try testing.expect(g.projectileCount >= 1);
    try testing.expect(hasEvent(&g, .bossShot));
}

test "projectile knocks the ball back without losing it" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.boss.fireTimer = 0.01;
    g.update(0.016, .{}); // boss fires
    try testing.expect(g.projectileCount >= 1);
    putBall(&g, 400, 160, 0, 100);
    var i: usize = 0;
    while (i < 30 and g.projectileCount > 0) : (i += 1) {
        g.update(0.016, .{});
    }
    try testing.expectEqual(@as(usize, 0), g.projectileCount);
    // projectile spent: ball velocity reversed, stunned
    try testing.expect(g.balls[0].vel.y < 0);
    try testing.expectApproxEqAbs(@as(f32, 100), speed(g.balls[0].vel), 1.0);
    try testing.expect(g.balls[0].stunTimer > 0);
    try testing.expectEqual(@as(usize, 1), g.ballCount);
}

test "boss shot stuns a ball it crosses on a slow frame" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    // Ball at y=320 rising at 600; boss shot at y=300 falling. At the
    // 1/20 s dt cap the ball's 30 px step crosses the shot, and a point
    // test at the ball's final position (y=290) would miss it; the swept
    // path must catch it.
    putBall(&g, 400, 320, 0, -600);
    g.projectiles[0] = .{ .pos = .init(400, 300), .vel = .init(0, ProjectileSpeed) };
    g.projectileCount = 1;
    g.update(0.05, .{});
    try testing.expect(g.balls[0].stunTimer > 0);
    try testing.expectEqual(@as(usize, 0), g.projectileCount);
}

test "boss drops capsules on hit like a brick" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.boss.hp = 30; // decoupled from the difficulty hp tuning
    var i: usize = 0;
    while (g.boss.hp > 0 and i < 100) : (i += 1) {
        g.boss.hitCooldown = 0;
        g.damageBoss(1);
    }
    try testing.expect(g.boss.hp <= 0);
    // 20% drop chance over 30 hits (seeded RNG): at least one capsule dropped
    try testing.expect(g.capsuleCount >= 1);
}

/// Fire a boss projectile straight into the paddle and run one frame.
fn bossShotAtPaddle(g: *Game) void {
    g.projectiles[0] = .{ .pos = .init(g.paddleX + 50, 562), .vel = .init(0, ProjectileSpeed) };
    g.projectileCount = 1;
    g.update(0.016, .{});
}

test "ladder: boss shot descends one tier, stun at the bottom rung" {
    var g = startedGame(1, .normal);
    g.startLevel(3);

    // enlarge -> normal: the enlarge timer is cancelled
    g.paddleTier = .enlarge;
    g.paddleSizeTimer = 5;
    bossShotAtPaddle(&g);
    try testing.expectEqual(PaddleTier.normal, g.paddleTier);
    try testing.expectEqual(@as(f32, 0), g.paddleSizeTimer);
    try testing.expectApproxEqAbs(@as(f32, PaddleW), g.paddleRect().w, 0.01);

    // normal -> shrink: a 10 s timer starts
    bossShotAtPaddle(&g);
    try testing.expectEqual(PaddleTier.shrink, g.paddleTier);
    try testing.expectApproxEqAbs(@as(f32, PaddleTierDuration), g.paddleSizeTimer, 0.02);
    try testing.expectApproxEqAbs(@as(f32, PaddleWShrunk), g.paddleRect().w, 0.01);

    // shrink -> stun: the paddle is stunned and the shrink timer keeps running
    bossShotAtPaddle(&g);
    try testing.expectEqual(PaddleTier.shrink, g.paddleTier);
    try testing.expectApproxEqAbs(@as(f32, PaddleStunTime), g.paddleStunTimer, 0.02);
    try testing.expect(g.paddleSizeTimer > 0);

    // the stunned paddle ignores movement
    const x0 = g.paddleX;
    g.update(0.016, .{ .moveDir = 1 });
    try testing.expectEqual(x0, g.paddleX);
}

test "ladder: expand climbs one tier and refreshes at the top" {
    var g = startedGame(1, .normal);

    // shrink -> normal: no timer on the way down to normal
    g.paddleTier = .shrink;
    g.paddleSizeTimer = 5;
    give(&g, .expand);
    g.update(0.016, .{});
    try testing.expectEqual(PaddleTier.normal, g.paddleTier);
    try testing.expectEqual(@as(f32, 0), g.paddleSizeTimer);
    try testing.expectApproxEqAbs(@as(f32, PaddleW), g.paddleRect().w, 0.01);

    // normal -> enlarge: a 10 s timer starts
    give(&g, .expand);
    g.update(0.016, .{});
    try testing.expectEqual(PaddleTier.enlarge, g.paddleTier);
    try testing.expectApproxEqAbs(@as(f32, PaddleTierDuration), g.paddleSizeTimer, 0.02);
    try testing.expectApproxEqAbs(@as(f32, PaddleWExpanded), g.paddleRect().w, 0.01);

    // enlarge -> refresh: the timer cancels and restarts
    g.paddleSizeTimer = 2;
    give(&g, .expand);
    g.update(0.016, .{});
    try testing.expectEqual(PaddleTier.enlarge, g.paddleTier);
    try testing.expectApproxEqAbs(@as(f32, PaddleTierDuration), g.paddleSizeTimer, 0.02);
}

test "ladder: curse-shrink descends one tier, refreshes at the bottom" {
    var g = startedGame(1, .normal);

    // enlarge -> normal: no timer
    g.paddleTier = .enlarge;
    g.paddleSizeTimer = 5;
    give(&g, .paddleShrink);
    g.update(0.016, .{});
    try testing.expectEqual(PaddleTier.normal, g.paddleTier);
    try testing.expectEqual(@as(f32, 0), g.paddleSizeTimer);

    // normal -> shrink: a 10 s timer starts
    give(&g, .paddleShrink);
    g.update(0.016, .{});
    try testing.expectEqual(PaddleTier.shrink, g.paddleTier);
    try testing.expectApproxEqAbs(@as(f32, PaddleTierDuration), g.paddleSizeTimer, 0.02);
    try testing.expectApproxEqAbs(@as(f32, PaddleWShrunk), g.paddleRect().w, 0.01);

    // shrink -> refresh: the timer cancels and restarts (no stun)
    g.paddleSizeTimer = 2;
    give(&g, .paddleShrink);
    g.update(0.016, .{});
    try testing.expectEqual(PaddleTier.shrink, g.paddleTier);
    try testing.expectApproxEqAbs(@as(f32, PaddleTierDuration), g.paddleSizeTimer, 0.02);
    try testing.expectEqual(@as(f32, 0), g.paddleStunTimer);
}

test "ladder: size timers decay to normal; stun leaves the ladder alone" {
    var g = startedGame(1, .normal);

    // an enlarge timer expiring drops to normal
    g.paddleTier = .enlarge;
    g.paddleSizeTimer = 0.01;
    g.update(0.016, .{});
    try testing.expectEqual(PaddleTier.normal, g.paddleTier);
    try testing.expectEqual(@as(f32, 0), g.paddleSizeTimer);

    // a shrink timer expiring drops to normal
    g.paddleTier = .shrink;
    g.paddleSizeTimer = 0.01;
    g.update(0.016, .{});
    try testing.expectEqual(PaddleTier.normal, g.paddleTier);
    try testing.expectEqual(@as(f32, 0), g.paddleSizeTimer);

    // stun alone changes neither size nor timer
    g.paddleTier = .shrink;
    g.paddleSizeTimer = 5;
    g.paddleStunTimer = PaddleStunTime;
    g.update(0.016, .{});
    try testing.expectEqual(PaddleTier.shrink, g.paddleTier);
    try testing.expectApproxEqAbs(@as(f32, 5 - 0.016), g.paddleSizeTimer, 0.001);
    try testing.expectApproxEqAbs(@as(f32, PaddleWShrunk), g.paddleRect().w, 0.01);
}

test "expand cancels the shrink and stun penalty" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    // boss shot: paddle shrinks, then a second shot stuns it
    bossShotAtPaddle(&g);
    try testing.expectEqual(PaddleTier.shrink, g.paddleTier);
    bossShotAtPaddle(&g);
    try testing.expect(g.paddleStunTimer > 0);

    // catching Expand lifts the penalty immediately
    give(&g, .expand);
    g.update(0.016, .{});
    try testing.expectEqual(PaddleTier.normal, g.paddleTier);
    try testing.expectEqual(@as(f32, 0), g.paddleSizeTimer);
    try testing.expectEqual(@as(f32, 0), g.paddleStunTimer);
    try testing.expectApproxEqAbs(@as(f32, PaddleW), g.paddleRect().w, 0.01);
}

test "boss defeat wins the game" {
    var g = startedGame(1, .normal);
    g.startLevel(15); // the final boss level (fight 4)
    g.boss.hp = 1;
    g.boss.splitDone = true; // isolate the defeat routing from the split
    g.eventCount = 0;
    putBall(&g, 400, 140, 0, -300);
    var i: usize = 0;
    while (i < 10 and g.boss.hp > 0) : (i += 1) g.update(0.016, .{});
    try testing.expectEqual(@as(i32, 0), g.boss.hp);
    try testing.expect(hasEvent(&g, .bossDefeat));
    try testing.expect(hasEvent(&g, .victory));
    try testing.expectEqual(Phase.victory, g.phase);
    try testing.expect(g.score >= PointsBossDefeat + PointsBossHit);
    try testing.expectEqual(g.score, g.highScore);
}

// ------------------------------------------------------------- M5 bosses

/// Start a boss-level game with a specific fight index (1..4). The boss HP
/// comes from the difficulty; the fight index gates the mechanics.
fn bossGame(seed: u64, diff: Difficulty, fight: u8) Game {
    var g = startedGame(seed, diff);
    g.startLevel(3);
    g.boss.fight = fight;
    return g;
}

test "boss hp is shared by all four fights and set per difficulty" {
    for ([_]Difficulty{ .easy, .normal, .hard }) |diff| {
        var g = startedGame(1, diff);
        g.startLevel(3);
        try testing.expectEqual(diffConfig(diff).bossHp, g.boss.hp);
        for ([_]u8{ 1, 2, 3, 4 }) |fight| {
            g.boss.fight = fight;
            try testing.expectEqual(diffConfig(diff).bossHp, g.boss.maxHp);
        }
    }
}

test "stacking gates unlock mechanics cumulatively" {
    // charger: bosses 2-4
    try testing.expect(!bossHasCharger(1));
    try testing.expect(bossHasCharger(2));
    try testing.expect(bossHasCharger(3));
    try testing.expect(bossHasCharger(4));
    // ghost: bosses 3-4
    try testing.expect(!bossHasGhost(1));
    try testing.expect(!bossHasGhost(2));
    try testing.expect(bossHasGhost(3));
    try testing.expect(bossHasGhost(4));
    // splitter: boss 4 only
    try testing.expect(!bossHasSplitter(1));
    try testing.expect(!bossHasSplitter(2));
    try testing.expect(!bossHasSplitter(3));
    try testing.expect(bossHasSplitter(4));
}

test "boss one is baseline: never charges, ghosts, or splits" {
    var g = bossGame(1, .normal, 1);
    g.boss.chargeTimer = 0.01;
    g.update(0.016, .{});
    try testing.expectEqual(ChargeState.idle, g.boss.chargeState); // no charger

    // ghost: fight 1 hits are always solid
    g.boss.hp = 100;
    g.boss.maxHp = 100;
    for (0..10) |_| {
        g.boss.hitCooldown = 0;
        try testing.expectEqual(HitResult.solid, g.hitBoss(1));
    }

    // split: fight 1 enters phase 2, never splits
    g.boss.hp = 14;
    g.boss.maxHp = 28;
    g.update(0.016, .{});
    try testing.expect(g.boss.active);
    try testing.expectEqual(@as(u8, 2), g.boss.phase);
    try testing.expectEqual(@as(usize, 0), g.miniCount);
}

test "boss two charges and mixed-fires but never ghosts or splits" {
    var g = bossGame(1, .normal, 2);
    g.boss.hp = 100;
    g.boss.maxHp = 100;
    for (0..10) |_| {
        g.boss.hitCooldown = 0;
        try testing.expectEqual(HitResult.solid, g.hitBoss(1)); // fight 2: no ghost
    }
    g.boss.hp = 14;
    g.boss.maxHp = 28;
    g.update(0.016, .{});
    try testing.expect(g.boss.active); // no split
    try testing.expectEqual(@as(usize, 0), g.miniCount);
}

test "boss three ghosts but never splits" {
    var g = bossGame(1, .normal, 3);
    g.boss.hp = 14;
    g.boss.maxHp = 28;
    g.update(0.016, .{});
    try testing.expect(g.boss.active); // no split
    try testing.expectEqual(@as(usize, 0), g.miniCount);
    try testing.expectEqual(@as(u8, 2), g.boss.phase);
}

test "charger: telegraph holds position, then the dive locks onto the paddle" {
    var g = bossGame(1, .normal, 2);
    g.paddleX = 600; // paddle far right
    g.boss.chargeTimer = 0.01;
    g.update(0.016, .{}); // timer expires -> telegraph
    try testing.expectEqual(ChargeState.telegraph, g.boss.chargeState);
    const x0 = g.boss.rect.x;
    const y0 = g.boss.rect.y;

    // telegraph ends -> diving; the body never snapped onto the paddle x
    g.boss.chargeTimer = 0.01;
    g.update(0.016, .{});
    try testing.expectEqual(ChargeState.diving, g.boss.chargeState);
    try testing.expectApproxEqAbs(x0, g.boss.rect.x, 0.01);
    try testing.expectApproxEqAbs(y0, g.boss.rect.y, 0.01);

    // the dive locks onto the paddle's centre at dive start: the total speed
    // stays BossDiveSpeed and the direction points from the body at the paddle
    try testing.expectApproxEqAbs(BossDiveSpeed, speed(g.boss.diveVel), 0.01);
    try testing.expect(g.boss.diveVel.y > 0); // the paddle is below
    try testing.expect(g.boss.diveVel.x > 0); // and to the right
    const pr = g.paddleRect();
    const bcx = x0 + BossSize.w / 2;
    const bcy = y0 + BossSize.h / 2;
    const pcx = g.paddleX + pr.w / 2;
    const pcy = pr.y + pr.h / 2;
    // cross product ~ 0: the aim vector points exactly at the paddle centre
    try testing.expectApproxEqAbs(
        g.boss.diveVel.x * (pcy - bcy),
        g.boss.diveVel.y * (pcx - bcx),
        0.5,
    );

    // one dive step moves along the locked velocity
    const bx = g.boss.rect.x;
    const by = g.boss.rect.y;
    g.update(0.016, .{});
    try testing.expectApproxEqAbs(bx + g.boss.diveVel.x * 0.016, g.boss.rect.x, 0.01);
    try testing.expectApproxEqAbs(by + g.boss.diveVel.y * 0.016, g.boss.rect.y, 0.01);

    // bottom reached without a catch: the dive commits — the body sinks
    // until it and its trail are fully off-screen, then re-enters from
    // above the screen and walks down to its patrol row
    g.boss.rect.y = WorldH - BossSize.h;
    g.update(0.016, .{});
    try testing.expectEqual(ChargeState.diving, g.boss.chargeState); // still sinking
    var i: usize = 0;
    while (i < 200 and g.boss.chargeState == .diving) : (i += 1) g.update(0.016, .{});
    try testing.expectEqual(ChargeState.returning, g.boss.chargeState);
    var j: usize = 0;
    while (j < 200 and g.boss.chargeState == .returning) : (j += 1) g.update(0.016, .{});
    try testing.expectEqual(ChargeState.idle, g.boss.chargeState);
    try testing.expectEqual(BossY, g.boss.rect.y);
    try testing.expect(g.boss.chargeTimer >= BossChargeMin and g.boss.chargeTimer <= BossChargeMax);
}

test "charger: a diagonal dive slides off the side wall" {
    var g = bossGame(1, .normal, 2);
    g.boss.chargeState = .diving;
    g.boss.diveHitPaddle = false;
    g.boss.diveVel = .init(-400, 300); // down-left, |v| = 500
    g.boss.rect.x = 20;
    const y0 = g.boss.rect.y;
    for (0..10) |_| g.update(0.016, .{}); // drives past the left wall
    try testing.expect(g.boss.rect.x < 0); // off-world: the wall no longer clips
    try testing.expect(g.boss.rect.y > y0); // keeps falling
    try testing.expectEqual(ChargeState.diving, g.boss.chargeState);
}

test "charger: a body off the side wall walks back in instead of teleporting" {
    var g = bossGame(1, .normal, 2);
    g.boss.chargeState = .idle;
    g.boss.chargeTimer = 99; // hold the charge off so patrol runs every frame
    g.boss.rect.x = -44;
    g.boss.dir = -1; // pointing outward, off the left edge
    g.update(0.016, .{});
    // the bounce flips dir inward and the body takes a step — it is not snapped to 0
    try testing.expectEqual(@as(f32, 1), g.boss.dir);
    try testing.expect(g.boss.rect.x < 0);
    var i: usize = 0;
    while (g.boss.rect.x < 0 and i < 200) : (i += 1) g.update(0.016, .{});
    try testing.expect(g.boss.rect.x >= 0); // walked back in over many frames
    try testing.expect(i > 1);
}

test "charger: the dive applies the ladder penalty on paddle overlap" {
    var g = bossGame(1, .normal, 2);
    g.paddleX = 350;
    g.boss.chargeState = .diving;
    g.boss.diveHitPaddle = false;
    g.boss.rect.x = 350;
    g.boss.rect.y = PaddleY - BossSize.h - 5; // just above the paddle
    g.eventCount = 0;
    g.update(0.016, .{}); // dives into the paddle
    try testing.expectEqual(PaddleTier.shrink, g.paddleTier); // normal -> shrink
    try testing.expect(hasEventTag(&g, .paddleHit));
}

test "charger: hits during the post-dive stun deal double damage" {
    var g = bossGame(1, .normal, 2);
    g.boss.chargeState = .stunned;
    g.boss.chargeTimer = BossStunTime;
    g.boss.hp = 10;
    g.boss.maxHp = 20;
    g.boss.hitCooldown = 0;
    const res = g.hitBoss(1);
    try testing.expectEqual(HitResult.solid, res);
    try testing.expectEqual(@as(i32, 8), g.boss.hp); // 10 - (1 * 2)
}

test "charger: dive hits are solid and the ghost run stays untouched" {
    var g = bossGame(1, .normal, 3); // fight 3 has ghosts
    g.boss.chargeState = .diving;
    g.boss.hp = 10;
    g.boss.maxHp = 20;
    g.boss.hitCooldown = 0;
    const res = g.hitBoss(1);
    try testing.expectEqual(HitResult.solid, res); // charge beats ghosting
    try testing.expectEqual(@as(i32, 9), g.boss.hp);
    try testing.expectEqual(@as(u8, 0), g.boss.ghostStreak); // no roll happened
}

test "charger: no fire while charging or ghosted" {
    var g = bossGame(1, .normal, 2);
    g.boss.fireTimer = 0.01;
    g.boss.chargeState = .telegraph;
    g.boss.chargeTimer = 0.3;
    g.update(0.016, .{});
    try testing.expectEqual(@as(usize, 0), g.projectileCount); // charging: no fire

    g.boss.chargeState = .idle;
    g.boss.ghosted = true;
    putBall(&g, 400, 90, 0, 0); // a ball inside the body holds the ghost
    g.boss.fireTimer = 0.01;
    g.update(0.016, .{});
    try testing.expectEqual(@as(usize, 0), g.projectileCount); // ghosted: no fire
}

test "charger: the dive launch and end emit their events" {
    var g = bossGame(1, .normal, 2);
    g.boss.chargeState = .idle;
    g.boss.chargeTimer = 0.01; // the next update rolls into the telegraph

    // idle -> telegraph: the wind-up event
    g.eventCount = 0;
    var i: usize = 0;
    while (i < 10 and g.boss.chargeState == .idle) : (i += 1) g.update(0.016, .{});
    try testing.expectEqual(ChargeState.telegraph, g.boss.chargeState);
    try testing.expect(hasEventTag(&g, .bossCharge));

    // telegraph -> diving: the dive-launch event
    g.eventCount = 0;
    i = 0;
    while (i < 60 and g.boss.chargeState == .telegraph) : (i += 1) g.update(0.016, .{});
    try testing.expectEqual(ChargeState.diving, g.boss.chargeState);
    try testing.expect(hasEventTag(&g, .bossDive));

    // The dive ends — caught by a ball or run out off-screen — and the
    // dive-end event fires as the body leaves the diving state.
    g.eventCount = 0;
    i = 0;
    while (i < 400 and g.boss.chargeState == .diving) : (i += 1) g.update(0.016, .{});
    try testing.expect(g.boss.chargeState != .diving);
    try testing.expect(hasEventTag(&g, .bossDiveEnd));
}

test "charger: the killing blow mid-dive stops the dive rush" {
    var g = bossGame(1, .normal, 2); // fight 2: charger, no splitter
    g.boss.chargeState = .diving;
    g.boss.hp = 1;
    g.eventCount = 0;
    _ = g.hitBoss(1); // the killing blow lands mid-dive
    try testing.expect(hasEventTag(&g, .bossDiveEnd));
}

test "charger: a diving body bounces the ball off at its own speed and the catch stuns it" {
    var g = bossGame(1, .normal, 2);
    g.boss.chargeState = .diving;
    g.boss.diveHitPaddle = false;
    g.boss.diveVel = .init(0, BossDiveSpeed); // straight down
    g.boss.rect.y = 100; // the body occupies y 100..160
    putBall(&g, 400, 163, 0, -380); // a ball under the belly, rising into it
    g.update(0.016, .{}); // contact + bounce
    const b = g.balls[0];
    try testing.expect(b.vel.y > 0); // knocked away from the body
    // The body is a brick for ball velocity: the bounce is static and the
    // ball's own speed is preserved — the dive's 500 px/s never feeds in.
    try testing.expectApproxEqAbs(380, speed(b.vel), 0.01);
    // The catch stuns the body in place, so it can never re-catch and drag
    // the ball down with it.
    try testing.expectEqual(ChargeState.stunned, g.boss.chargeState);
    // And the ball is genuinely clear of the body a few frames later.
    for (0..10) |_| g.update(0.016, .{});
    try testing.expect(g.balls[0].pos.y > g.boss.rect.y + g.boss.rect.h); // below the body
}

test "charger: a body flying home bounces the ball at its own speed — the crawl regression" {
    var g = bossGame(1, .normal, 2);
    g.boss.chargeState = .returning;
    g.boss.rect.y = 100; // below the patrol row (BossY 60): flying up its lane
    putBall(&g, 400, 163, 0, -380); // a rising ball into the belly
    g.update(0.016, .{}); // contact + bounce
    const b = g.balls[0];
    try testing.expect(b.vel.y > 0); // knocked away from the body
    // The old moving-body reflection absorbed the ball here: a body flying up
    // at 250 px/s with the ball dropped it to ~120 px/s — the crawl that made
    // boss fights feel dead. The static bounce preserves the ball's speed.
    try testing.expectApproxEqAbs(380, speed(b.vel), 0.01);
}

test "charger: a stunned body pops an overlapped ball out, speed unchanged" {
    var g = bossGame(1, .normal, 2);
    g.boss.chargeState = .stunned;
    g.boss.chargeTimer = BossStunTime;
    putBall(&g, 400, 126, 0, -380); // rising into the body's bottom edge (60..120)
    g.update(0.016, .{});
    const b = g.balls[0];
    try testing.expect(b.vel.y > 0); // bounced off the bottom edge
    // A stunned (or respawned) body is still: the bounce is the plain static
    // one, speed untouched.
    try testing.expectApproxEqAbs(380, speed(b.vel), 0.01);
}

test "charger: a caught dive stuns in place, then flies home" {
    var g = bossGame(1, .normal, 2);
    g.boss.chargeState = .diving;
    g.boss.diveHitPaddle = false;
    g.boss.diveHitBall = false;
    g.boss.diveVel = .init(0, BossDiveSpeed); // straight down
    g.boss.rect.x = 320;
    g.boss.rect.y = 100;
    putBall(&g, 400, 163, 0, -380); // a ball under the belly, rising into it
    g.update(0.016, .{}); // contact above the paddle row: the dive ends here
    try testing.expectEqual(ChargeState.stunned, g.boss.chargeState);
    try testing.expectApproxEqAbs(BossStunTime, g.boss.chargeTimer, 0.02);
    try testing.expect(g.boss.rect.y > BossY); // stunned where it caught, no teleport

    // the stun ends: the body flies home up its lane instead of idling
    g.boss.chargeTimer = 0.01;
    g.update(0.016, .{});
    try testing.expectEqual(ChargeState.returning, g.boss.chargeState);
    var i: usize = 0;
    while (i < 120 and g.boss.chargeState == .returning) : (i += 1) g.update(0.016, .{});
    try testing.expectEqual(ChargeState.idle, g.boss.chargeState);
    try testing.expectEqual(BossY, g.boss.rect.y);
    // and it re-arms with a fresh roll
    try testing.expect(g.boss.chargeTimer >= BossChargeMin and g.boss.chargeTimer <= BossChargeMax);
}

test "charger: a catch in the paddle row never stuns — the dive runs out" {
    var g = bossGame(1, .normal, 2);
    g.boss.chargeState = .diving;
    g.boss.diveHitPaddle = false;
    g.boss.diveHitBall = false;
    g.boss.diveVel = .init(0, BossDiveSpeed);
    g.boss.rect.x = 320;
    g.boss.rect.y = PaddleY - BossSize.h + 5; // bottom edge 5px into the paddle row
    putBall(&g, 400, 545, 0, -380); // contact inside the row
    g.update(0.016, .{});
    try testing.expectEqual(ChargeState.diving, g.boss.chargeState); // no place-stun
    try testing.expect(g.balls[0].vel.y > 0); // but the ball is still bounced off
    // the dive runs to the end: sinks off-screen, re-enters above the
    // screen, and walks down to the patrol row
    var i: usize = 0;
    while (i < 200 and g.boss.chargeState == .diving) : (i += 1) g.update(0.016, .{});
    try testing.expectEqual(ChargeState.returning, g.boss.chargeState);
    var j: usize = 0;
    while (j < 200 and g.boss.chargeState == .returning) : (j += 1) g.update(0.016, .{});
    try testing.expectEqual(ChargeState.idle, g.boss.chargeState);
    try testing.expectEqual(BossY, g.boss.rect.y);
}

test "charger: a missed dive sinks fully off-screen before reappearing" {
    var g = bossGame(1, .normal, 2);
    g.boss.chargeState = .diving;
    g.boss.diveHitPaddle = false;
    g.boss.diveHitBall = false;
    g.boss.diveVel = .init(0, BossDiveSpeed);
    g.boss.rect.x = 100;
    putBall(&g, 400, 300, 200, 0); // drifting clear of the dive lane
    g.boss.rect.y = WorldH - BossSize.h; // bottom edge at the floor
    g.update(0.016, .{});
    try testing.expectEqual(ChargeState.diving, g.boss.chargeState); // no vanish yet
    try testing.expect(g.boss.rect.y > WorldH - BossSize.h); // keeps sinking
    // body and trail fully off-screen: only then does it re-enter — from
    // above the screen, walking down to its patrol row, no stun
    var i: usize = 0;
    while (i < 200 and g.boss.chargeState == .diving) : (i += 1) g.update(0.016, .{});
    try testing.expectEqual(ChargeState.returning, g.boss.chargeState);
    try testing.expectApproxEqAbs(-BossSize.h, g.boss.rect.y, 0.01); // re-entered above the screen
    var j: usize = 0;
    while (j < 200 and g.boss.chargeState == .returning) : (j += 1) g.update(0.016, .{});
    try testing.expectEqual(ChargeState.idle, g.boss.chargeState);
    try testing.expectEqual(BossY, g.boss.rect.y); // arrived at the patrol row
    try testing.expect(g.boss.chargeTimer >= BossChargeMin and g.boss.chargeTimer <= BossChargeMax);
}

test "charger: interval is a random 8-12s (phase 2: 6-9s)" {
    var g = bossGame(1, .normal, 2);
    try testing.expect(g.boss.chargeTimer >= BossChargeMin and g.boss.chargeTimer <= BossChargeMax);
    g.boss.phase = 2;
    g.boss.chargeState = .stunned;
    g.boss.chargeTimer = 0.01;
    g.update(0.016, .{}); // stun ends -> idle, re-armed at a rolled phase-2 interval
    try testing.expectEqual(ChargeState.idle, g.boss.chargeState);
    try testing.expect(g.boss.chargeTimer >= BossChargeMinPhase2 and g.boss.chargeTimer <= BossChargeMaxPhase2);

    // A phase transition pulls a counting-down charge to the phase-2 band,
    // never lengthening it.
    g.boss.phase = 1;
    g.boss.chargeState = .idle;
    g.boss.chargeTimer = 11.0;
    g.boss.hp = @divTrunc(g.boss.maxHp, 2);
    g.update(0.016, .{});
    try testing.expectEqual(@as(u8, 2), g.boss.phase);
    try testing.expectEqual(ChargeState.idle, g.boss.chargeState);
    try testing.expect(g.boss.chargeTimer <= BossChargeMaxPhase2);
}

test "ghost: pass-through deals no damage and ghosts the body" {
    var g = bossGame(7, .normal, 3);
    g.boss.hp = 1000;
    g.boss.maxHp = 1000;
    var sawGhost = false;
    var sawSolid = false;
    for (0..60) |_| {
        g.boss.hitCooldown = 0;
        g.boss.ghostGate = 0; // the beat only ticks on frames; clear it to keep rolling
        const hp0 = g.boss.hp;
        switch (g.hitBoss(1)) {
            .ghost => {
                sawGhost = true;
                try testing.expectEqual(hp0, g.boss.hp); // no damage
                try testing.expect(g.boss.ghosted); // the body is ghosted
            },
            .solid => {
                sawSolid = true;
                try testing.expect(g.boss.hp < hp0);
            },
            .blocked => {},
        }
    }
    try testing.expect(sawGhost);
    try testing.expect(sawSolid);
}

test "ghost: the streak cap forces a solid hit after two ghosts" {
    var g = bossGame(7, .normal, 3);
    g.boss.hp = 1000;
    g.boss.maxHp = 1000;
    g.boss.ghostStreak = GhostStreakMax; // already ghosted twice
    g.boss.hitCooldown = 0;
    g.boss.ghostGate = 0;
    try testing.expectEqual(HitResult.solid, g.hitBoss(1)); // the cap forces it
    try testing.expectEqual(@as(u8, 0), g.boss.ghostStreak); // and the solid breaks the run

    // the beat works the same way: while gated, every hit is solid
    g.boss.ghostGate = GhostGap;
    for (0..20) |_| {
        g.boss.hitCooldown = 0;
        try testing.expectEqual(HitResult.solid, g.hitBoss(1));
    }

    // the beat is wall-clock: with no solid hit to re-arm it, frames drain
    // it to zero on their own
    g.boss.ghostGate = GhostGap;
    var elapsed: f32 = 0;
    while (g.boss.ghostGate > 0) : (elapsed += 0.5) g.update(0.5, .{});
    try testing.expectApproxEqAbs(GhostGap, elapsed, 0.5);
}

test "ghost: a blocked bounce breaks the ghost run" {
    var g = bossGame(7, .normal, 3);
    g.boss.hp = 1000;
    g.boss.maxHp = 1000;
    g.boss.ghostStreak = 1; // mid-run
    g.boss.hitCooldown = 0.2; // inside the bounce window: contact is blocked
    try testing.expectEqual(HitResult.blocked, g.hitBoss(1));
    try testing.expectEqual(@as(u8, 0), g.boss.ghostStreak); // the run is broken
}

test "ghost: solid hits arm the 2s beat, ghosts leave it alone" {
    var g = bossGame(7, .normal, 3);
    g.boss.hp = 1000;
    g.boss.maxHp = 1000;
    // a gated hit is solid and re-arms the beat
    g.boss.ghostGate = GhostGap;
    g.boss.hitCooldown = 0;
    try testing.expectEqual(HitResult.solid, g.hitBoss(1));
    try testing.expectApproxEqAbs(GhostGap, g.boss.ghostGate, 0.001);
    try testing.expectEqual(@as(u8, 0), g.boss.ghostStreak);
    // a ghost hit leaves the beat alone and pushes the streak
    g.boss.ghostGate = 0;
    var sawGhost = false;
    for (0..60) |_| {
        g.boss.hitCooldown = 0;
        g.boss.ghostGate = 0;
        if (g.hitBoss(1) == .ghost) {
            sawGhost = true;
            break;
        }
    }
    try testing.expect(sawGhost);
    try testing.expectApproxEqAbs(@as(f32, 0), g.boss.ghostGate, 0.001);
    try testing.expectEqual(@as(u8, 1), g.boss.ghostStreak);
}

test "ghost: a ghosted body lets the ball pass through, then turns solid" {
    var g = bossGame(1, .normal, 3);
    g.boss.hp = 100;
    g.boss.maxHp = 100;
    g.boss.ghosted = true;
    putBall(&g, 400, 110, 0, -380); // inside the body, rising through it
    g.update(0.016, .{});
    try testing.expect(g.balls[0].vel.y < 0); // passed through: no bounce
    try testing.expectApproxEqAbs(@as(f32, -380), g.balls[0].vel.y, 0.01);
    try testing.expectEqual(@as(i32, 100), g.boss.hp); // no damage
    try testing.expect(g.boss.ghosted); // the ghost holds while the ball is inside
    // fly the ball out: the moment it is gone, he is solid again
    var i: usize = 0;
    while (i < 30 and g.boss.ghosted) : (i += 1) g.update(0.016, .{});
    try testing.expect(!g.boss.ghosted);
    // and the next contact bounces
    g.boss.ghostGate = GhostGap; // the beat is up: this contact is solid
    g.boss.hitCooldown = 0;
    putBall(&g, 400, 163, 0, -380); // under the body again, rising into it
    var j: usize = 0;
    while (j < 30 and g.balls[0].vel.y < 0) : (j += 1) g.update(0.016, .{});
    try testing.expect(g.balls[0].vel.y > 0); // bounced off the solid body
}

test "ghost: a charge wins over the ghost — a dive hit stays solid and catches" {
    var g = bossGame(1, .normal, 3);
    g.boss.ghosted = true;
    g.boss.chargeState = .diving;
    g.boss.diveHitPaddle = false;
    g.boss.diveHitBall = false;
    g.boss.diveVel = .init(0, BossDiveSpeed);
    g.boss.rect.y = 100;
    putBall(&g, 400, 163, 0, -380);
    g.update(0.016, .{});
    try testing.expect(!g.boss.ghosted); // the dive cleared the ghost
    try testing.expect(g.balls[0].vel.y > 0); // bounced off, not passed through
    try testing.expectEqual(ChargeState.stunned, g.boss.chargeState); // and caught
}

test "ghost: a laser passes through a ghosted body" {
    var g = bossGame(1, .normal, 3);
    g.boss.hp = 100;
    g.boss.maxHp = 100;
    g.boss.ghosted = true;
    putBall(&g, 400, 90, 0, 0); // a ball inside holds the ghost
    g.lasers[0] = .{ .pos = .init(400, 130) }; // just under the body
    g.laserCount = 1;
    g.update(0.016, .{});
    try testing.expectEqual(@as(usize, 1), g.laserCount); // the bolt flew on
    try testing.expectEqual(@as(i32, 100), g.boss.hp); // no damage
    try testing.expect(g.lasers[0].pos.y < 130); // and it kept climbing
}

test "fireball doubles solid hits but ghost hits still pass through" {
    var g = bossGame(7, .normal, 3);
    g.boss.hp = 1000;
    g.boss.maxHp = 1000;
    // roll until a solid fireball hit (dmg 2) lands: it deals 2
    var sawSolid = false;
    for (0..60) |_| {
        g.boss.hitCooldown = 0;
        g.boss.ghostGate = 0; // keep the rolls coming
        const hp0 = g.boss.hp;
        if (g.hitBoss(2) == .solid) {
            try testing.expectEqual(hp0 - 2, g.boss.hp); // fireball doubles
            sawSolid = true;
            break;
        }
    }
    try testing.expect(sawSolid);
    // a ghost hit passes through for no damage even with the fireball
    var sawGhost = false;
    for (0..60) |_| {
        g.boss.hitCooldown = 0;
        g.boss.ghostGate = 0;
        g.boss.ghostStreak = 0; // isolate the roll from the streak cap
        const hp0 = g.boss.hp;
        if (g.hitBoss(2) == .ghost) {
            try testing.expectEqual(hp0, g.boss.hp);
            sawGhost = true;
            break;
        }
    }
    try testing.expect(sawGhost);
}

test "volley cycle: phase one fires aimed, -30, +30 and wraps" {
    var g = bossGame(1, .normal, 2);
    g.boss.rect.x = 320; // boss center x = 400
    g.boss.dir = 0; // hold still: the boss moves before firing each frame
    g.paddleX = 350; // paddle center x = 400 -> aimed is straight down
    g.boss.volleyStep = 0;

    const v0 = fireOneShot(&g); // aimed
    try testing.expectApproxEqAbs(@as(f32, 0), v0.x, 0.5);
    try testing.expect(v0.y > 0);
    const v1 = fireOneShot(&g); // -30
    try testing.expect(v1.x < 0);
    try testing.expectApproxEqAbs(ProjectileSpeed * 0.5, @abs(v1.x), 1.0);
    const v2 = fireOneShot(&g); // +30
    try testing.expect(v2.x > 0);
    try testing.expectApproxEqAbs(ProjectileSpeed * 0.5, @abs(v2.x), 1.0);
    // the cycle wrapped back to aimed
    try testing.expectEqual(@as(u8, 0), g.boss.volleyStep);
    // every shot keeps the projectile speed
    try testing.expectApproxEqAbs(ProjectileSpeed, speed(v0), 0.5);
    try testing.expectApproxEqAbs(ProjectileSpeed, speed(v1), 0.5);
    try testing.expectApproxEqAbs(ProjectileSpeed, speed(v2), 0.5);
}

test "volley cycle: phase two widens the spread to 45 degrees" {
    var g = bossGame(1, .normal, 2);
    g.boss.phase = 2;
    _ = fireOneShot(&g); // aimed
    const v1 = fireOneShot(&g); // -45
    const v2 = fireOneShot(&g); // +45
    const expectX = ProjectileSpeed * @sin(45.0 * std.math.pi / 180.0);
    try testing.expect(v1.x < 0);
    try testing.expect(v2.x > 0);
    try testing.expectApproxEqAbs(expectX, @abs(v1.x), 1.0);
    try testing.expectApproxEqAbs(expectX, @abs(v2.x), 1.0);
}

test "aimed shots point at the paddle position at fire time" {
    var g = bossGame(1, .normal, 2);
    g.boss.rect.x = 320; // boss center x = 400
    g.boss.dir = 0; // hold still: the boss moves before firing each frame
    g.paddleX = 600; // paddle center x = 650 -> aimed shot angles right
    const v = fireOneShot(&g); // aimed
    const bcx = g.boss.rect.x + BossSize.w / 2;
    const bcy = BossY + BossSize.h;
    const pcx = g.paddleX + g.paddleRect().w / 2;
    const dx = pcx - bcx;
    const dy = PaddleY - bcy;
    const len = @sqrt(dx * dx + dy * dy);
    try testing.expect(v.x > 0); // toward the paddle
    try testing.expectApproxEqAbs(dx / len * ProjectileSpeed, v.x, 0.5);
    try testing.expectApproxEqAbs(dy / len * ProjectileSpeed, v.y, 0.5);
}

test "splitter: splits at half hp, conserving hp and firing one bonus" {
    var g = bossGame(1, .normal, 4);
    g.boss.hp = 14;
    g.boss.maxHp = 28;
    g.score = 0;
    g.eventCount = 0;
    g.update(0.016, .{}); // phase check -> split
    try testing.expect(!g.boss.active);
    try testing.expectEqual(@as(usize, 2), g.miniCount);
    try testing.expectEqual(@as(i32, 7), g.minis[0].hp); // ceil
    try testing.expectEqual(@as(i32, 7), g.minis[1].hp); // floor
    try testing.expectEqual(@as(i32, 14), g.minis[0].hp + g.minis[1].hp); // conserved
    try testing.expectEqual(@as(i64, PointsPhaseBonus), g.score); // +500 once
    try testing.expect(hasEventTag(&g, .bossSplit));
    // the lower mini starts as the single charger
    try testing.expect(g.minis[1].isCharger);
    try testing.expect(!g.minis[0].isCharger);
}

test "splitter: killing a diving mini stops the dive rush" {
    var g = bossGame(1, .normal, 4);
    g.boss.hp = 14;
    g.boss.maxHp = 28;
    g.update(0.016, .{}); // split -> minis[1] is the charger
    g.minis[1].chargeState = .diving;
    g.minis[1].hp = 1;
    g.eventCount = 0;
    _ = g.hitMini(1, 1); // the killing blow lands mid-dive
    try testing.expect(!g.minis[1].alive);
    try testing.expect(hasEventTag(&g, .bossDiveEnd));
    // the mini bursts where it stood instead of vanishing
    try testing.expect(hasEventTag(&g, .miniDefeat));
    const m = g.minis[1];
    try testing.expect(hasEvent(&g, .{ .miniDefeat = Vec2.init(m.rect.x + m.rect.w / 2, m.rect.y + m.rect.h / 2) }));
}

test "splitter: splitting mid-dive stops the dive rush" {
    var g = bossGame(1, .normal, 4);
    g.boss.hp = 14;
    g.boss.maxHp = 28;
    g.boss.chargeState = .diving; // the boss is mid-dive when it hits half hp
    g.eventCount = 0;
    g.update(0.016, .{}); // phase check -> split
    try testing.expect(!g.boss.active);
    try testing.expect(hasEventTag(&g, .bossDiveEnd));
}

test "splitter: odd remaining hp splits ceil to the top mini" {
    var g = bossGame(1, .normal, 4);
    g.boss.hp = 15;
    g.boss.maxHp = 30;
    g.update(0.016, .{});
    try testing.expectEqual(@as(i32, 8), g.minis[0].hp); // ceil(15/2)
    try testing.expectEqual(@as(i32, 7), g.minis[1].hp); // floor(15/2)
    try testing.expectEqual(@as(i32, 15), g.minis[0].hp + g.minis[1].hp);
}

test "splitter: minis move horizontally only" {
    var g = bossGame(1, .normal, 4);
    g.boss.hp = 14;
    g.boss.maxHp = 28;
    g.update(0.016, .{}); // split
    const x0 = g.minis[0].rect.x;
    const y0 = g.minis[0].rect.y;
    for (0..20) |_| g.update(0.016, .{});
    try testing.expectEqual(y0, g.minis[0].rect.y); // no vertical drift
    try testing.expect(g.minis[0].rect.x != x0); // moved horizontally
}

test "splitter: the charger mini reappears in its own lane after a dive" {
    var g = bossGame(1, .normal, 4);
    g.boss.hp = 14;
    g.boss.maxHp = 28;
    g.update(0.016, .{}); // split; the lower mini is the charger
    const laneY = g.minis[1].rect.y; // the lower mini's own lane, below the top one
    try testing.expect(laneY > g.minis[0].rect.y);

    // run the charge cycle: telegraph -> dive -> sink out -> re-enter above
    // the screen -> walk down to its own lane
    g.minis[1].chargeTimer = 0.01;
    var i: usize = 0;
    var sawReturn = false;
    while (i < 400 and !sawReturn) : (i += 1) {
        g.update(0.016, .{});
        if (g.minis[1].chargeState == .returning) sawReturn = true;
    }
    try testing.expect(sawReturn);
    try testing.expectApproxEqAbs(-MiniH, g.minis[1].rect.y, 0.01); // re-entered above the screen
    var j: usize = 0;
    while (j < 400 and g.minis[1].chargeState == .returning) : (j += 1) g.update(0.016, .{});
    // it must arrive in its own lane, not in the top mini's lane
    try testing.expectApproxEqAbs(laneY, g.minis[1].rect.y, 0.01);
}

test "splitter: a ghost roll passes a hit through the mini for no damage" {
    var g = bossGame(1, .normal, 4);
    g.boss.hp = 14;
    g.boss.maxHp = 28;
    g.update(0.016, .{}); // split -> 7/7 minis
    g.minis[0].hp = 100;
    g.minis[0].maxHp = 100;
    var sawGhost = false;
    for (0..60) |_| {
        g.minis[0].hitCooldown = 0;
        g.minis[0].ghostGate = 0; // keep the rolls coming
        const hp0 = g.minis[0].hp;
        switch (g.hitMini(0, 1)) {
            .ghost => {
                sawGhost = true;
                try testing.expectEqual(hp0, g.minis[0].hp); // no damage
                try testing.expect(g.minis[0].ghosted); // the body is ghosted
                break;
            },
            .solid => try testing.expect(g.minis[0].hp < hp0),
            .blocked => {},
        }
    }
    try testing.expect(sawGhost);
}

test "splitter: each mini enters phase two at half of its own hp" {
    var g = bossGame(1, .normal, 4);
    g.boss.hp = 14;
    g.boss.maxHp = 28;
    g.update(0.016, .{}); // split -> 7/7 minis
    g.minis[0].hp = 3; // below half of 7
    g.update(0.016, .{});
    try testing.expectEqual(@as(u8, 2), g.minis[0].phase);
    try testing.expectEqual(@as(u8, 1), g.minis[1].phase); // the other is untouched
}

test "splitter: minis spawn with a fresh ghost slate" {
    var g = bossGame(1, .normal, 4);
    g.boss.hp = 14;
    g.boss.maxHp = 28;
    g.update(0.016, .{}); // split
    try testing.expectEqual(@as(u8, 0), g.minis[0].ghostStreak);
    try testing.expectEqual(@as(f32, 0), g.minis[0].ghostGate);
    try testing.expect(!g.minis[0].ghosted);
    try testing.expectEqual(@as(u8, 0), g.minis[1].ghostStreak);
    try testing.expectEqual(@as(f32, 0), g.minis[1].ghostGate);
    try testing.expect(!g.minis[1].ghosted);
}

test "splitter: the survivor inherits the charger role when the charger dies" {
    var g = bossGame(1, .normal, 4);
    g.boss.hp = 14;
    g.boss.maxHp = 28;
    g.update(0.016, .{}); // split; the lower mini is the charger
    try testing.expect(g.minis[1].isCharger);
    g.minis[1].hitCooldown = 0;
    g.minis[1].hp = 1;
    _ = g.hitMini(1, 5); // solid, kills the lower mini
    try testing.expect(!g.minis[1].alive);
    try testing.expect(g.minis[0].alive);
    try testing.expect(g.minis[0].isCharger); // inherited
}

test "splitter: defeating both minis wins the game" {
    var g = startedGame(1, .normal);
    g.startLevel(15); // the final boss level: fight 4 maps here
    try testing.expectEqual(@as(u8, 4), g.boss.fight);
    g.boss.hp = 14;
    g.boss.maxHp = 28;
    g.update(0.016, .{}); // split
    g.minis[0].hitCooldown = 0;
    _ = g.hitMini(0, 99);
    g.minis[1].hitCooldown = 0;
    _ = g.hitMini(1, 99);
    try testing.expectEqual(Phase.victory, g.phase);
    try testing.expect(hasEventTag(&g, .bossDefeat));
    try testing.expect(hasEventTag(&g, .miniDefeat)); // the winning blow bursts too
    try testing.expect(hasEventTag(&g, .victory));
}

/// Fire one boss shot and return its velocity (clearing any prior shots).
fn fireOneShot(g: *Game) Vec2 {
    g.projectileCount = 0;
    g.boss.fireTimer = 0.01;
    g.boss.chargeState = .idle;
    g.boss.ghosted = false;
    g.update(0.016, .{});
    return g.projectiles[0].vel;
}

test "same seed produces identical games" {
    var a = startedGame(99, .normal);
    var b = startedGame(99, .normal);
    a.update(0.016, .{});
    b.update(0.016, .{});
    a.update(0.016, .{ .action = true });
    b.update(0.016, .{ .action = true });
    var i: usize = 0;
    while (i < 120) : (i += 1) {
        const dir: f32 = if (i % 20 < 10) 1 else -1;
        a.update(0.016, .{ .moveDir = dir });
        b.update(0.016, .{ .moveDir = dir });
    }
    try testing.expectEqual(a.balls[0].pos.x, b.balls[0].pos.x);
    try testing.expectEqual(a.balls[0].pos.y, b.balls[0].pos.y);
    try testing.expectEqual(a.score, b.score);
    try testing.expectEqual(a.paddleX, b.paddleX);
}

test "trackFor maps game state to a music track" {
    // title has a dedicated track; victory and game over share the ending
    try testing.expectEqual(Track.title, trackFor(.title, 0, false));
    try testing.expectEqual(Track.ending, trackFor(.victory, 4, true));
    try testing.expectEqual(Track.ending, trackFor(.gameOver, 0, false));
    try testing.expectEqual(Track.ending, trackFor(.gameOver, 4, true));
    // the boss track wins whenever the boss is active, in any other phase
    try testing.expectEqual(Track.boss, trackFor(.playing, 4, true));
    try testing.expectEqual(Track.boss, trackFor(.paused, 4, true));
    // a boss level clears into the ending theme — the same theme the victory
    // screen uses — even while the dead boss is still flagged active
    try testing.expectEqual(Track.ending, trackFor(.levelClear, 3, true));
    // brick levels rotate through the three level themes
    try testing.expectEqual(Track.level1, trackFor(.playing, 0, false));
    try testing.expectEqual(Track.level2, trackFor(.playing, 1, false));
    try testing.expectEqual(Track.level3, trackFor(.playing, 2, false));
    try testing.expectEqual(Track.level1, trackFor(.playing, 3, false));
    // the rotation keeps cycling across the 16-level progression
    try testing.expectEqual(Track.level2, trackFor(.playing, 4, false));
    try testing.expectEqual(Track.level3, trackFor(.playing, 5, false));
    // a brick-level clear keeps the current level's track
    try testing.expectEqual(Track.level2, trackFor(.levelClear, 1, false));
}

// ------------------------------------------------------------- M2: bricks

test "moving and gift bricks score like standard bricks" {
    try testing.expectEqual(@as(i64, 50), Game.scoreForBrick(.moving, 1));
    try testing.expectEqual(@as(i64, 50), Game.scoreForBrick(.gift, 1));
    try testing.expectEqual(@as(i64, 400), Game.scoreForBrick(.moving, 20)); // combo cap
}

test "moving group slides at 60 px/s and stays contiguous" {
    var g = startedGame(1, .normal);
    g.startLevel(3); // boss level: no level bricks, clean slate
    putBrick(&g, 0, .moving, 5, 3);
    putBrick(&g, 1, .moving, 6, 3);
    const x0 = g.bricks[0].rect.x;
    const gap = g.bricks[1].rect.x - g.bricks[0].rect.x;
    g.update(0.1, .{}); // 60 px/s * 0.1 s = 6 px
    try testing.expectApproxEqAbs(x0 + 6, g.bricks[0].rect.x, 0.01);
    try testing.expectApproxEqAbs(gap, g.bricks[1].rect.x - g.bricks[0].rect.x, 0.01);
}

test "moving group bounces off the side walls" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    putBrick(&g, 0, .moving, 13, 3); // x 675..725; the right wall is at 800
    var peak: f32 = 0;
    var fell = false;
    var i: usize = 0;
    while (i < 400) : (i += 1) {
        g.update(0.016, .{});
        const x = g.bricks[0].rect.x;
        if (x > peak) {
            peak = x;
        } else if (peak > 700) {
            fell = true; // past the peak near the wall: it turned around
        }
    }
    try testing.expect(peak >= 749); // actually reached the wall
    try testing.expect(peak <= 750.01); // never past it (right edge = 800)
    try testing.expect(fell);
}

test "moving group reverses at steel and never overlaps it" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    putBrick(&g, 0, .moving, 4, 3); // x 225..275
    putBrick(&g, 1, .steel, 6, 3); // x 325..375: one cell of headroom
    var peak: f32 = 0;
    var i: usize = 0;
    while (i < 400) : (i += 1) {
        g.update(0.016, .{});
        peak = @max(peak, g.bricks[0].rect.x);
    }
    try testing.expect(peak > 225); // it moved
    try testing.expect(peak <= 275.01); // stopped at the steel, never inside it
}

test "moving brick breaks in one hit like a standard brick" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.eventCount = 0;
    putBrick(&g, 0, .moving, 7, 3); // x 375..425, y 174..198
    putBall(&g, 400, 200, 0, -300);
    g.update(0.016, .{});
    try testing.expect(!g.bricks[0].alive);
    try testing.expectEqual(@as(i64, 50), g.score);
    try testing.expect(hasEvent(&g, .{ .brickDestroyed = .moving }));
}

test "gift brick always drops exactly one capsule from the gift pool" {
    // pool contract: the seven good kinds plus gamble; no curses.
    try testing.expectEqual(@as(usize, 8), giftCapsulePool.len);
    for (giftCapsulePool) |k| {
        try testing.expect(k != .inverted);
        try testing.expect(k != .overdrive);
        try testing.expect(k != .paddleShrink);
        try testing.expect(k != .chaos);
        try testing.expect(k == .gamble or k == .expand or k == .slow or
            k == .laser or k == .sticky or k == .multiball or k == .life or
            k == .fireball);
    }
    // behaviourally: every gift break spawns exactly one capsule, and it is
    // always drawn from the pool.
    var g = startedGame(3, .normal);
    g.startLevel(3);
    var i: usize = 0;
    while (i < 60) : (i += 1) {
        g.capsuleCount = 0;
        putBrick(&g, 0, .gift, 7, 3);
        g.destroyBrick(0);
        try testing.expectEqual(@as(usize, 1), g.capsuleCount);
        const kind = g.capsules[0].kind;
        var inPool = false;
        for (giftCapsulePool) |k| {
            if (k == kind) inPool = true;
        }
        try testing.expect(inPool);
    }
}

test "gift brick breaks in one hit and scores 50" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.eventCount = 0;
    putBrick(&g, 0, .gift, 7, 3);
    putBall(&g, 400, 200, 0, -300);
    g.update(0.016, .{});
    try testing.expect(!g.bricks[0].alive);
    try testing.expectEqual(@as(i64, 50), g.score);
    try testing.expect(hasEvent(&g, .{ .brickDestroyed = .gift }));
}

test "two moving groups in a row never pass through each other" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    // Left group at cols 2-3 (x 125..225); right group at cols 9-10 (x 475..575).
    putBrick(&g, 0, .moving, 2, 3);
    putBrick(&g, 1, .moving, 3, 3);
    putBrick(&g, 2, .moving, 9, 3);
    putBrick(&g, 3, .moving, 10, 3);
    g.bricks[2].slideDir = -1; // right group slides left, toward the left group
    g.bricks[3].slideDir = -1;
    var i: usize = 0;
    while (i < 600) : (i += 1) {
        g.update(0.016, .{});
        // Right group's left edge vs. left group's right edge: they may touch
        // but never cross.
        const gap = g.bricks[2].rect.x - (g.bricks[1].rect.x + 50);
        try testing.expect(gap >= -0.01);
    }
}

test "explosion spares a moving brick that slid out of the blast" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    // Explosive at (7,3): x 375..425; the blast covers x 325..475.
    putBrick(&g, 0, .explosive, 7, 3);
    // A moving brick starts grid-adjacent at (8,3) (x 425..475, inside the
    // blast) and slides right, out of the blast.
    putBrick(&g, 1, .moving, 8, 3);
    var i: usize = 0;
    while (i < 100) : (i += 1) g.update(0.016, .{}); // ~96 px to the right
    try testing.expect(g.bricks[1].rect.x > 475); // now outside the blast
    g.destroyBrick(0);
    try testing.expect(!g.bricks[0].alive);
    try testing.expect(g.bricks[1].alive); // slid out: spared
}

test "explosion catches a moving brick that slid into the blast" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    // Explosive at (7,3): x 375..425; the blast covers x 325..475.
    putBrick(&g, 0, .explosive, 7, 3);
    // A moving brick starts two cells away at (10,3) — grid-non-adjacent to
    // the explosive — and slides left into the blast.
    putBrick(&g, 1, .moving, 10, 3);
    g.bricks[1].slideDir = -1;
    var i: usize = 0;
    while (i < 80) : (i += 1) g.update(0.016, .{}); // ~77 px to the left
    const x = g.bricks[1].rect.x;
    try testing.expect(x > 425); // has not reached the explosive yet
    try testing.expect(x < 475); // but its left edge is inside the blast
    g.destroyBrick(0);
    try testing.expect(!g.bricks[0].alive);
    try testing.expect(!g.bricks[1].alive); // rect overlaps the blast: caught
}

// ------------------------------------------------------------- M3: bumpers

test "bumper scores 25 times the combo multiplier" {
    try testing.expectEqual(@as(i64, 25), Game.scoreForBrick(.bumper, 1));
    try testing.expectEqual(@as(i64, 200), Game.scoreForBrick(.bumper, 20)); // combo cap
}

test "ball bounces off a bumper: kick, combo, score, no drop" {
    var g = startedGame(1, .normal);
    g.startLevel(3); // clean slate
    g.eventCount = 0;
    putBrick(&g, 0, .bumper, 7, 3); // cell x 375..425, y 174..198; circle center (400,186)
    putBall(&g, 400, 240, 0, -300);
    var hit = false;
    var i: usize = 0;
    while (i < 60 and !hit) : (i += 1) {
        g.update(0.016, .{});
        hit = hasEventTag(&g, .bumperBounce);
    }
    try testing.expect(hit);
    try testing.expect(g.bricks[0].alive); // never destroyed
    try testing.expectEqual(@as(i64, 25), g.score);
    try testing.expectEqual(@as(u8, 1), g.combo);
    try testing.expectEqual(@as(usize, 0), g.capsuleCount); // no capsule drops
    // Speed kick: 300 + 30 = 330, bounced back downward.
    const b = g.balls[0];
    try testing.expect(b.vel.y > 0);
    try testing.expectApproxEqAbs(@as(f32, 330), speed(b.vel), 0.5);
}

test "bumper kick caps at BallSpeedCap" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.eventCount = 0;
    putBrick(&g, 0, .bumper, 7, 3);
    putBall(&g, 400, 240, 0, -590); // 590 + 30 would overshoot the cap
    var hit = false;
    var i: usize = 0;
    while (i < 60 and !hit) : (i += 1) {
        g.update(0.016, .{});
        hit = hasEventTag(&g, .bumperBounce);
    }
    try testing.expect(hit);
    try testing.expectApproxEqAbs(BallSpeedCap, speed(g.balls[0].vel), 0.5);
}

test "a bumper kick and a paddle hit in the same frame both apply" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.eventCount = 0;
    putBrick(&g, 0, .bumper, 7, 15); // circle centre (400, 522), just above the paddle
    putBall(&g, 400, 552, 0, -500); // rising into the bumper; the dt cap carries it back to the paddle
    g.update(0.05, .{});
    try testing.expect(hasEventTag(&g, .bumperBounce));
    try testing.expect(hasEvent(&g, .paddleBounce));
    // The paddle reads the post-bumper speed, not the frame-start one:
    // 500 + BumperKick + PaddleKick.
    try testing.expectApproxEqAbs(@as(f32, 500 + BumperKick + PaddleKick), speed(g.balls[0].vel), 0.5);
}

test "laser is absorbed by a bumper without damaging it" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.eventCount = 0;
    putBrick(&g, 0, .bumper, 7, 3); // x 375..425, y 174..198
    g.paddleX = 350; // paddle center x = 400, straight under the bumper
    g.laserTimer = 2; // autofire
    var fired = false;
    var i: usize = 0;
    while (i < 120) : (i += 1) {
        g.update(0.016, .{});
        if (g.laserCount > 0) fired = true;
        if (fired and g.laserCount == 0) break; // the shot died on the bumper
    }
    try testing.expect(fired);
    try testing.expect(g.bricks[0].alive); // bumper survives
    try testing.expectEqual(@as(i64, 0), g.score); // no points
    try testing.expectEqual(@as(u8, 0), g.combo); // no combo
    try testing.expect(hasEventTag(&g, .bumperBounce)); // absorbed feedback fired
}

test "explosions never destroy a bumper" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    putBrick(&g, 0, .explosive, 7, 3); // x 375..425; blast covers x 325..475
    putBrick(&g, 1, .bumper, 8, 3); // x 425..475: inside the blast
    g.destroyBrick(0); // triggers explodeNeighbors
    try testing.expect(!g.bricks[0].alive);
    try testing.expect(g.bricks[1].alive); // bumper spared
    try testing.expectEqual(@as(i64, 150), g.score); // only the explosive scored
}

test "a bumper alone does not block the level-clear check" {
    var g = startedGame(1, .normal);
    g.startLevel(0);
    g.brickCount = 0; // wipe level 1's bricks
    putBrick(&g, 0, .bumper, 7, 3);
    try testing.expectEqual(@as(usize, 0), g.aliveBrickCount());
    g.update(0.016, .{});
    try testing.expectEqual(Phase.levelClear, g.phase);
}

test "moving group is blocked by a bumper" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    putBrick(&g, 0, .moving, 5, 3); // x 275..325
    putBrick(&g, 1, .bumper, 6, 3); // x 325..375: immediately to the right
    const x0 = g.bricks[0].rect.x;
    g.update(0.1, .{}); // 60 px/s * 0.1 s = 6 px of travel if unblocked
    try testing.expectEqual(x0, g.bricks[0].rect.x); // blocked: never moves
    try testing.expectEqual(@as(f32, -1), g.bricks[0].slideDir); // reversed
}

// ---------------------------------------------------------------- M6: medals & persistence

test "loadSave mirrors the stored high score and clears dirty" {
    var g = Game.init(1);
    var s = Save{};
    s.highScore = 4242;
    s.medals[2].speedrun[1] = true;
    g.loadSave(s);
    try testing.expectEqual(@as(i64, 4242), g.highScore);
    try testing.expect(!g.saveDirty);
    try testing.expect(g.save.medals[2].speedrun[1]);
}

test "clearing under par awards the speedrun medal" {
    var g = startedGame(1, .normal);
    g.levelTime = levels.parTimes[0] - 0.5;
    g.clearLevel();
    try testing.expectEqual(Phase.levelClear, g.phase);
    try testing.expect(g.save.medals[1].speedrun[0]);
    try testing.expect(g.saveDirty);
}

test "the speedrun boundary: clearing exactly at par does not count" {
    var g = startedGame(1, .normal);
    g.levelTime = levels.parTimes[0]; // == par: not under
    g.clearLevel();
    try testing.expect(!g.save.medals[1].speedrun[0]);
    // …but the clear itself still awards Flawless.
    try testing.expect(g.save.medals[1].flawless[0]);
}

test "flawless medal: a lost ball forfeits it for the level" {
    var g = startedGame(1, .normal);
    try testing.expect(!g.ballLostThisLevel);
    // Drop the ball: the life loss flips the flag.
    g.lives = 2;
    putBall(&g, 400, 620, 0, 200);
    g.update(0.016, .{});
    try testing.expect(g.ballLostThisLevel);
    g.clearLevel();
    try testing.expect(!g.save.medals[1].flawless[0]);
    try testing.expect(g.save.medals[1].speedrun[0]); // still under par
}

test "the flawless flag resets at every level start" {
    var g = startedGame(1, .normal);
    g.ballLostThisLevel = true;
    g.startLevel(1);
    try testing.expect(!g.ballLostThisLevel);
}

test "beating the final boss awards the champion medal" {
    var g = startedGame(1, .normal);
    g.startLevel(15); // the final boss level
    g.score = 777;
    g.levelTime = 1; // well under the hand-set boss par
    g.damageBoss(9999);
    try testing.expectEqual(Phase.victory, g.phase);
    try testing.expect(g.save.medals[1].champion);
    // The final boss level earns its Speedrun and Flawless like any clear.
    try testing.expect(g.save.medals[1].speedrun[15]);
    try testing.expect(g.save.medals[1].flawless[15]);
    try testing.expect(g.saveDirty);
    // The run's score (boss hit + defeat points included) is banked.
    try testing.expectEqual(g.score, g.save.highScore);
}

test "replaying an already-medalled level writes nothing" {
    var g = startedGame(1, .normal);
    g.levelTime = 1;
    g.clearLevel(); // earns speedrun + flawless on level 1
    g.saveDirty = false; // pretend main.zig persisted the save
    g.startLevel(0);
    g.levelTime = 1;
    g.clearLevel(); // the same medals again: no flip, no write
    try testing.expect(g.save.medals[1].speedrun[0]);
    try testing.expect(g.save.medals[1].flawless[0]);
    try testing.expect(!g.saveDirty);
}

test "touch START starts a run even with the cursor on the STAGE SELECT row" {
    var g = Game.init(1);
    g.update(0.016, .{ .moveY = 1 }); // hybrid: move the keyboard cursor first
    g.update(0.016, .{});
    g.update(0.016, .{ .moveY = 1 });
    g.update(0.016, .{});
    try testing.expectEqual(@as(u8, 2), g.menuRow);
    g.update(0.016, .{ .startPressed = true }); // touch: tap START
    try testing.expectEqual(Phase.playing, g.phase);
    try testing.expectEqual(@as(usize, 0), g.levelIndex);
    try testing.expectEqual(@as(i64, 0), g.score);
}

test "medals are isolated per difficulty" {
    var g = startedGame(1, .easy);
    g.levelTime = 1;
    g.clearLevel(); // easy earns speedrun + flawless on level 1
    try testing.expect(g.save.medals[0].speedrun[0]);
    try testing.expect(g.save.medals[0].flawless[0]);
    // Switching to hard shows an empty set; easy's flags stay put.
    g.difficulty = .hard;
    try testing.expect(!g.difficultyMedals().speedrun[0]);
    try testing.expect(!g.difficultyMedals().flawless[0]);
    try testing.expect(!g.difficultyMedals().champion);
    try testing.expect(g.save.medals[0].speedrun[0]);
    g.difficulty = .easy;
    try testing.expect(g.difficultyMedals().speedrun[0]);
}

test "game over banks the high score into the save" {
    var g = startedGame(1, .normal);
    g.score = 900;
    g.save.highScore = 100;
    g.lives = 1;
    putBall(&g, 400, 620, 0, 200);
    g.update(0.016, .{});
    try testing.expectEqual(Phase.gameOver, g.phase);
    try testing.expectEqual(@as(i64, 900), g.save.highScore);
    try testing.expect(g.saveDirty);
    try testing.expectEqual(@as(i64, 900), g.highScore);
}

test "a lower score never lowers the saved high score" {
    var g = startedGame(1, .normal);
    g.save.highScore = 5000;
    g.score = 10;
    g.lives = 1;
    putBall(&g, 400, 620, 0, 200);
    g.update(0.016, .{});
    try testing.expectEqual(Phase.gameOver, g.phase);
    try testing.expectEqual(@as(i64, 5000), g.save.highScore);
    try testing.expect(!g.saveDirty); // nothing changed: no write needed
}

// -------------------------------------------------- M7: 16-level progression

test "the base ball speed sits under the cap" {
    try testing.expect(BaseBallSpeed < BallSpeedCap);
}

test "boss levels run the four stacked fights; brick levels run no boss" {
    const bossLevels = [_]struct { level: usize, fight: u8 }{
        .{ .level = 3, .fight = 1 },
        .{ .level = 7, .fight = 2 },
        .{ .level = 11, .fight = 3 },
        .{ .level = 15, .fight = 4 },
    };
    var g = startedGame(1, .normal);
    for (bossLevels) |c| {
        g.startLevel(c.level);
        try testing.expect(g.boss.active);
        try testing.expectEqual(c.fight, g.boss.fight);
    }
    g.startLevel(4);
    try testing.expect(!g.boss.active);
}

test "boss levels do not auto-clear: the boss carries the level" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.update(0.016, .{});
    try testing.expectEqual(@as(usize, 0), g.aliveBrickCount()); // no bricks…
    try testing.expectEqual(Phase.playing, g.phase); // …so nothing auto-clears
}

test "beating an early boss: the clear screen follows the kill, then advances" {
    var g = startedGame(1, .normal);
    g.startLevel(3); // boss 1 on level 4
    g.boss.hp = 1;
    g.eventCount = 0;
    g.damageBoss(99);
    // the kill rings the jingle and clears the level in the same frame —
    // no frozen beat between the two
    try testing.expectEqual(Phase.levelClear, g.phase);
    try testing.expect(hasEvent(&g, .bossDefeat));
    try testing.expect(hasEventTag(&g, .victory));
    try testing.expect(hasEvent(&g, .levelClear));
    // the clear screen's confirm advances to the next level (startedGame
    // leaves the action button pressed, so release it before confirming)
    g.update(0.016, .{});
    g.update(0.016, .{ .action = true });
    try testing.expectEqual(Phase.playing, g.phase);
    try testing.expectEqual(@as(usize, 4), g.levelIndex);
}

test "the last ball lost on the boss-kill frame: the clear screen holds, the life is not spent" {
    var g = startedGame(1, .normal);
    g.startLevel(3); // boss 1 on level 4
    g.lives = 1;
    g.boss.hp = 1;
    // a bolt inside the body kills the boss this frame…
    g.lasers[0] = .{ .pos = .init(WorldW / 2, BossY + BossSize.h / 2) };
    g.laserCount = 1;
    putBall(&g, 400, WorldH + 10, 0, 300); // …while the last ball drops off the bottom
    g.eventCount = 0;
    g.update(0.016, .{});
    try testing.expectEqual(Phase.levelClear, g.phase); // the clear screen, not game over
    try testing.expectEqual(@as(i32, 1), g.lives); // the fatal loss is forgiven
    try testing.expect(hasEvent(&g, .ballLost));
    try testing.expect(!hasEventTag(&g, .gameOver));
}

test "a non-fatal ball loss on the boss-kill frame still spends the life" {
    var g = startedGame(1, .normal);
    g.startLevel(3);
    g.lives = 2;
    g.boss.hp = 1;
    g.lasers[0] = .{ .pos = .init(WorldW / 2, BossY + BossSize.h / 2) };
    g.laserCount = 1;
    putBall(&g, 400, WorldH + 10, 0, 300);
    g.update(0.016, .{});
    try testing.expectEqual(Phase.levelClear, g.phase);
    try testing.expectEqual(@as(i32, 1), g.lives); // 2 -> 1: the loss is real
}

test "beating the final boss on the ball-loss frame wins the game" {
    var g = startedGame(1, .normal);
    g.startLevel(15); // the final boss level
    g.lives = 1;
    g.boss.hp = 1;
    g.lasers[0] = .{ .pos = .init(WorldW / 2, BossY + BossSize.h / 2) };
    g.laserCount = 1;
    putBall(&g, 400, WorldH + 10, 0, 300);
    g.update(0.016, .{});
    try testing.expectEqual(Phase.victory, g.phase); // not game over
    try testing.expectEqual(@as(i32, 1), g.lives);
}

test "the laser clears the last brick on the ball-loss frame: the level clears" {
    var g = startedGame(1, .normal);
    g.startLevel(0);
    g.lives = 1;
    g.brickCount = 0;
    putBrick(&g, 0, .standard, 7, 3); // one brick; a bolt inside it clears the level
    g.lasers[0] = .{ .pos = .init(400, 90 + 3 * 28 + 12) };
    g.laserCount = 1;
    putBall(&g, 400, WorldH + 10, 0, 300);
    g.update(0.016, .{});
    try testing.expectEqual(Phase.levelClear, g.phase);
    try testing.expectEqual(@as(i32, 1), g.lives); // the fatal loss is forgiven
}

test "par times cover the estimated clear time on normal" {
    for (0..levels.LEVEL_COUNT) |i| {
        const hits: f32 = if (levels.bossFight(i) != null)
            @floatFromInt(diffConfig(.normal).bossHp) // the boss soaks its HP in hits
        else
            levels.hitsNeeded(levels.levelData[i]);
        const min = levels.estimatedClearSeconds(hits, BaseBallSpeed);
        try testing.expect(levels.parTimes[i] >= min);
    }
}

test "every stage is selectable and startable from the grid" {
    for (0..levels.LEVEL_COUNT) |s| {
        var g = Game.init(1);
        g.update(0.016, .{ .moveY = 1 }); // GAME START row
        g.update(0.016, .{});
        g.update(0.016, .{ .moveY = 1 }); // STAGE SELECT row
        g.update(0.016, .{});
        g.update(0.016, .{ .action = true }); // open stage select
        try testing.expectEqual(Phase.stageSelect, g.phase);
        g.update(0.016, .{});
        g.update(0.016, .{ .selectStage = @intCast(s) }); // tap the tile
        try testing.expectEqual(Phase.playing, g.phase);
        try testing.expectEqual(s, g.levelIndex);
        try testing.expectEqual(s, g.stage);
    }
}

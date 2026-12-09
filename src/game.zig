//! Pure game logic: state machine, scoring, power-ups, boss, events.
//! No raylib imports — fully unit-testable. See SPEC.md.

const std = @import("std");
const physics = @import("physics.zig");
const levels = @import("levels.zig");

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
/// Sticky is timed like the other power-ups, but longer: one ball may be
/// held for this long, then it is released automatically.
pub const StickyDuration: f32 = 15;
pub const ShrinkDuration: f32 = 10;
pub const PaddleStunTime: f32 = 1.0;
pub const BallStunTime: f32 = 0.5;
pub const BossHitCooldown: f32 = 0.3;
pub const BossSize = Rect.init(0, 0, 160, 60);
pub const BossY: f32 = 60;
pub const BossSpeed: f32 = 80;
pub const BossSpeedPhase2: f32 = 140;
pub const BossFireInterval: f32 = 2.2;
pub const BossFireIntervalPhase2: f32 = 1.0;

pub const ComboCap: u8 = 8;
pub const PointsPerBrick: i64 = 50;
pub const PointsTough: i64 = 100;
pub const PointsExplosive: i64 = 150;
pub const PointsBossHit: i64 = 100;
pub const PointsPhaseBonus: i64 = 500;
pub const PointsLevelClear: i64 = 1000;
pub const PointsBossDefeat: i64 = 5000;
pub const PointsPerSecondUnderPar: i64 = 20;

pub const SpeedUpPerBricks: u32 = 10;
pub const SpeedUpFactor: f32 = 1.08;
pub const PerLevelSpeedStep: f32 = 0.08;

// ---------------------------------------------------------------- difficulty

pub const Difficulty = enum { easy, normal, hard };

pub const DiffConfig = struct {
    lives: i32,
    ballSpeed: f32,
    bossHp: i32,
    capsuleChance: f32, // per destroyed brick and per boss hit
};

pub fn diffConfig(d: Difficulty) DiffConfig {
    return switch (d) {
        .easy => .{ .lives = 5, .ballSpeed = 300, .bossHp = 20, .capsuleChance = 0.30 },
        .normal => .{ .lives = 3, .ballSpeed = 380, .bossHp = 30, .capsuleChance = 0.20 },
        .hard => .{ .lives = 1, .ballSpeed = 450, .bossHp = 40, .capsuleChance = 0.10 },
    };
}

// ---------------------------------------------------------------- entities

pub const PowerUp = enum { expand, slow, laser, sticky, multiball, life };

pub const Brick = struct {
    kind: BrickKind = .standard,
    hp: u8 = 1,
    col: u8 = 0,
    row: u8 = 0,
    rect: Rect = .{},
    alive: bool = false,
};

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
    hp: i32 = 0,
    maxHp: i32 = 0,
    rect: Rect = .{},
    dir: f32 = 1,
    fireTimer: f32 = 0,
    phase: u8 = 1,
    hitCooldown: f32 = 0,
    flashTimer: f32 = 0,
    active: bool = false,
};

// ---------------------------------------------------------------- events

pub const Event = union(enum) {
    brickDestroyed: BrickKind,
    brickCracked,
    steelBounce,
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
};

pub const Input = struct {
    moveDir: f32 = 0,
    moveY: f32 = 0, // menu navigation: title rows and the pause menu options
    action: bool = false,
    pause: bool = false,
    // Touch UI selections, one-shot: main.zig sets these on the frame a tile
    // or button is tapped (see touchui.zig). Keyboard/gamepad never set them.
    selectDifficulty: ?u8 = null, // title: tap difficulty tile (0=easy..2=hard)
    selectStage: ?u8 = null, // title: tap stage tile (0-based)
    pickPause: ?u8 = null, // pause menu: 0 = CONTINUE, 1 = QUIT
};

pub const Phase = enum { title, playing, paused, levelClear, gameOver, victory };

/// Background music track (OGGs in src/music/, embedded at compile time).
pub const Track = enum { title, level1, level2, level3, boss, ending };

/// Which track fits the current game state. The boss level always plays the
/// boss track; the four brick levels rotate through the three level themes;
/// victory and game over share the ending theme.
pub fn trackFor(phase: Phase, levelIndex: usize, bossActive: bool) Track {
    return switch (phase) {
        .title => .title,
        .gameOver, .victory => .ending,
        .playing, .paused, .levelClear => if (bossActive)
            .boss
        else
            switch (levelIndex) {
                1 => .level2,
                2 => .level3,
                else => .level1, // levels 0 and 3 (and any out-of-range fallback)
            },
    };
}

pub const MaxEvents: usize = 64;

// ---------------------------------------------------------------- game

pub const Game = struct {
    phase: Phase = .title,
    difficulty: Difficulty = .normal,
    stage: usize = 0, // title stage selection (0-based), persists across title visits
    menuRow: u8 = 0, // title menu cursor: 0 = difficulty row, 1 = stage row
    pauseMenuIndex: u8 = 0, // pause menu cursor: 0 = continue, 1 = quit
    levelIndex: usize = 0,

    score: i64 = 0,
    highScore: i64 = 0,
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

    paddleX: f32 = 0,

    expandTimer: f32 = 0,
    slowTimer: f32 = 0,
    laserTimer: f32 = 0,
    stickyTimer: f32 = 0, // > 0: balls caught on the paddle are held (max one)
    laserCooldown: f32 = 0,
    shrinkTimer: f32 = 0, // boss shot hit: paddle is smaller
    paddleStunTimer: f32 = 0, // boss shot hit while shrunk: paddle can't move

    // Sign of the last paddle movement; every ball release fires this way.
    // Initialized to right when a game starts from the title, and it
    // persists across level starts.
    paddleDir: f32 = 1,

    levelTime: f32 = 0,
    bricksDestroyedTotal: u32 = 0,

    events: [MaxEvents]Event = undefined,
    eventCount: usize = 0,

    prevAction: bool = false,
    prevPause: bool = false,
    prevMoveDir: f32 = 0,
    prevMoveY: f32 = 0,

    // last level-clear tally (for the level clear screen)
    lastClearScore: i64 = 0,
    lastTimeBonus: i64 = 0,

    rng: std.Random.DefaultPrng = undefined,

    pub fn init(seed: u64) Game {
        return .{ .rng = std.Random.DefaultPrng.init(seed) };
    }

    pub fn startLevel(self: *Game, index: usize) void {
        self.levelIndex = index;
        self.phase = .playing;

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

        if (index == levels.LEVEL_COUNT - 1) {
            const cfg = diffConfig(self.difficulty);
            self.boss = .{
                .hp = cfg.bossHp,
                .maxHp = cfg.bossHp,
                .rect = .init((WorldW - BossSize.w) / 2, BossY, BossSize.w, BossSize.h),
                .dir = 1,
                .fireTimer = BossFireInterval,
                .phase = 1,
                .hitCooldown = 0,
                .flashTimer = 0,
                .active = true,
            };
        } else {
            self.boss = .{};
        }

        self.capsuleCount = 0;
        self.laserCount = 0;
        self.projectileCount = 0;
        self.expandTimer = 0;
        self.slowTimer = 0;
        self.laserTimer = 0;
        self.stickyTimer = 0;
        self.laserCooldown = 0;
        self.shrinkTimer = 0;
        self.paddleStunTimer = 0;
        self.combo = 0;
        self.levelTime = 0;
        self.bricksDestroyedTotal = 0;
        self.eventCount = 0;
        self.paddleX = (WorldW - PaddleW) / 2;
        self.spawnStuckBall();
    }

    pub fn scoreForBrick(kind: BrickKind, combo: u8) i64 {
        const mult = @min(combo, ComboCap);
        const base: i64 = switch (kind) {
            .standard => PointsPerBrick,
            .tough => PointsTough,
            .steel => 0, // steel is never destroyed; bounces score nothing
            .explosive => PointsExplosive,
        };
        return base * @as(i64, mult);
    }

    pub fn timeBonusFor(elapsed: f32, par: f32) i64 {
        const under = par - elapsed;
        if (under <= 0) return 0;
        return @as(i64, @intFromFloat(@floor(under))) * PointsPerSecondUnderPar;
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

        switch (self.phase) {
            .title => {
                // Touch: tapping a tile selects its value directly (no row
                // cursor on touch — the tiles ARE the menu).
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
                if (input.selectStage) |s| {
                    if (s < levels.LEVEL_COUNT and s != self.stage) {
                        self.stage = s;
                        self.emit(.menuMove);
                    }
                }
                // Keyboard/gamepad: up/down toggles the menu row (wrap);
                // left/right changes the active row's option (clamped).
                if (moveYEdge) {
                    self.menuRow = 1 - self.menuRow;
                    self.emit(.menuMove);
                }
                if (moveEdge) {
                    if (self.menuRow == 0) {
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
                    } else {
                        const next: ?usize = if (input.moveDir > 0 and self.stage + 1 < levels.LEVEL_COUNT)
                            self.stage + 1
                        else if (input.moveDir < 0 and self.stage > 0)
                            self.stage - 1
                        else
                            null;
                        if (next) |s| {
                            self.stage = s;
                            self.emit(.menuMove);
                        }
                    }
                }
                if (actionEdge) {
                    self.score = 0;
                    self.combo = 0;
                    self.lives = diffConfig(self.difficulty).lives;
                    self.paddleDir = 1; // a fresh game always serves to the right
                    self.startLevel(self.stage);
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
                        self.highScore = @max(self.highScore, self.score);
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
                        self.highScore = @max(self.highScore, self.score);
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
        const w = if (self.shrinkTimer > 0)
            PaddleWShrunk
        else if (self.expandTimer > 0)
            PaddleWExpanded
        else
            PaddleW;
        return Rect.init(self.paddleX, PaddleY, w, PaddleH);
    }

    // ---------------------------------------------------------------- private

    fn harder(d: Difficulty) Difficulty {
        return switch (d) {
            .easy => .normal,
            .normal => .hard,
            .hard => .hard,
        };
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

    fn emit(self: *Game, e: Event) void {
        if (self.eventCount < MaxEvents) {
            self.events[self.eventCount] = e;
            self.eventCount += 1;
        }
    }

    fn currentBallSpeed(self: *const Game) f32 {
        const base = diffConfig(self.difficulty).ballSpeed;
        return base * (1 + PerLevelSpeedStep * @as(f32, @floatFromInt(self.levelIndex)));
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
        const base = self.currentBallSpeed();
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

    /// Bricks that still must be destroyed to clear the level. Steel is
    /// indestructible, so it never counts — otherwise levels with steel
    /// could never be beaten.
    fn aliveBrickCount(self: *const Game) usize {
        var n: usize = 0;
        for (self.bricks[0..self.brickCount]) |b| {
            if (b.alive and b.kind != .steel) n += 1;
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
        self.expandTimer = @max(0, self.expandTimer - dt);
        self.slowTimer = @max(0, self.slowTimer - dt);
        self.laserTimer = @max(0, self.laserTimer - dt);
        self.laserCooldown = @max(0, self.laserCooldown - dt);
        self.shrinkTimer = @max(0, self.shrinkTimer - dt);
        self.paddleStunTimer = @max(0, self.paddleStunTimer - dt);
        const hadSticky = self.stickyTimer > 0;
        self.stickyTimer = @max(0, self.stickyTimer - dt);
        // Sticky ran out: nothing stays held, every held ball goes now.
        if (hadSticky and self.stickyTimer == 0) self.releaseHeldBalls();

        const pr = self.paddleRect();
        if (self.paddleStunTimer <= 0) {
            const dir = input.moveDir;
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
        if (self.ballCount == 0) self.loseLife();

        self.updateCapsules(dt);
        self.updateLasers(dt);
        self.updateProjectiles(dt);
        if (self.boss.active and self.phase == .playing) self.updateBoss(dt);

        if (self.phase == .playing and self.levelIndex < levels.LEVEL_COUNT - 1 and self.aliveBrickCount() == 0) {
            self.clearLevel();
        }
    }

    fn stepBallCollide(self: *Game, b: *Ball, dt: f32) void {
        const factor: f32 = if (self.slowTimer > 0) 0.6 else 1.0;
        const s = speedOf(b.vel);
        const scaled = Vec2.init(b.vel.x * factor, b.vel.y * factor);

        var rects: [levels.MAX_BRICKS]Rect = undefined;
        var map: [levels.MAX_BRICKS]u16 = undefined;
        var n: usize = 0;
        for (self.bricks[0..self.brickCount], 0..) |br, i| {
            if (br.alive) {
                rects[n] = br.rect;
                map[n] = @intCast(i);
                n += 1;
            }
        }

        const oldPos = b.pos;
        const r = physics.stepBall(b.pos, scaled, b.radius, dt, WorldW, rects[0..n]);
        b.pos = r.pos;
        const ns = speedOf(r.vel);
        if (ns > 0) b.vel = Vec2.init(r.vel.x * s / ns, r.vel.y * s / ns);
        if (r.wallHits > 0) self.emit(.wallBounce);

        var hi: usize = 0;
        while (hi < r.hitCount) : (hi += 1) {
            const idx = map[r.hits[hi].index];
            if (self.bricks[idx].alive) self.hitBrick(idx);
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
                b.vel = physics.paddleBounce(s, offset);
                b.pos.y = pr.y - b.radius;
                self.combo = 0;
                self.emit(.paddleBounce);
                // One hold slot: with a ball already held, extras bounce off.
                if (self.stickyTimer > 0 and !self.anyBallHeld()) {
                    b.stuck = true;
                    b.stuckOffset = hp.x - (pr.x + pr.w / 2);
                    b.vel = .{};
                }
            }
        }

        if (self.boss.active) {
            if (physics.ballRectCollision(b.pos, b.radius, self.boss.rect)) |col| {
                b.pos.x += col.normal.x * col.depth;
                b.pos.y += col.normal.y * col.depth;
                const dot = b.vel.x * col.normal.x + b.vel.y * col.normal.y;
                if (dot < 0) b.vel = physics.reflect(b.vel, col.normal);
                self.damageBoss();
            }
        }
    }

    fn hitBrick(self: *Game, idx: usize) void {
        const br = &self.bricks[idx];
        switch (br.kind) {
            .steel => self.emit(.steelBounce),
            .tough => {
                if (br.hp > 1) {
                    br.hp -= 1;
                    self.emit(.brickCracked);
                } else {
                    self.destroyBrick(idx);
                }
            },
            .standard, .explosive => self.destroyBrick(idx),
        }
    }

    fn destroyBrick(self: *Game, idx: usize) void {
        const br = &self.bricks[idx];
        const kind = br.kind;
        br.alive = false;
        self.combo = @min(self.combo + 1, ComboCap);
        self.score += scoreForBrick(kind, self.combo);
        self.bricksDestroyedTotal += 1;
        self.emit(.{ .brickDestroyed = kind });

        if (kind == .explosive) self.explodeNeighbors(br.col, br.row);

        if (kind != .steel and kind != .explosive and
            self.capsuleCount < MaxCapsules and
            self.rng.random().float(f32) < diffConfig(self.difficulty).capsuleChance)
        {
            self.dropCapsule(br.rect);
        }

        if (self.bricksDestroyedTotal % SpeedUpPerBricks == 0) self.speedUpBalls();
    }

    fn explodeNeighbors(self: *Game, col: u8, row: u8) void {
        var dr: i32 = -1;
        while (dr <= 1) : (dr += 1) {
            var dc: i32 = -1;
            while (dc <= 1) : (dc += 1) {
                if (dc == 0 and dr == 0) continue;
                const c = @as(i32, col) + dc;
                const r = @as(i32, row) + dr;
                if (c < 0 or c >= levels.MAX_COLS or r < 0 or r >= levels.MAX_ROWS) continue;
                for (self.bricks[0..self.brickCount], 0..) |*other, i| {
                    if (other.alive and other.col == @as(u8, @intCast(c)) and
                        other.row == @as(u8, @intCast(r)) and other.kind != .steel)
                    {
                        self.destroyBrick(i);
                    }
                }
            }
        }
    }

    fn dropCapsule(self: *Game, rect: Rect) void {
        const kinds = [_]PowerUp{ .expand, .slow, .laser, .sticky, .multiball, .life };
        const kind = kinds[self.rng.random().intRangeAtMost(usize, 0, kinds.len - 1)];
        self.capsules[self.capsuleCount] = .{
            .pos = .init(rect.x + rect.w / 2, rect.y + rect.h / 2),
            .kind = kind,
        };
        self.capsuleCount += 1;
        self.emit(.capsuleDropped);
    }

    fn speedUpBalls(self: *Game) void {
        for (self.balls[0..self.ballCount]) |*b| {
            const s = speedOf(b.vel);
            if (s <= 0) continue;
            const ns = @min(s * SpeedUpFactor, BallSpeedCap);
            b.vel = Vec2.init(b.vel.x * ns / s, b.vel.y * ns / s);
        }
    }

    fn loseLife(self: *Game) void {
        self.lives -= 1;
        self.combo = 0;
        self.emit(.ballLost);
        if (self.lives <= 0) {
            self.phase = .gameOver;
            self.emit(.gameOver);
            self.highScore = @max(self.highScore, self.score);
            return;
        }
        self.expandTimer = 0;
        self.slowTimer = 0;
        self.laserTimer = 0;
        self.stickyTimer = 0;
        self.shrinkTimer = 0;
        self.paddleStunTimer = 0;
        self.capsuleCount = 0;
        self.laserCount = 0;
        self.projectileCount = 0;
        self.paddleX = (WorldW - PaddleW) / 2;
        self.spawnStuckBall();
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
                self.expandTimer = EffectDuration;
                // Expand cancels the boss-shot penalty: back to full size
                // immediately, and any stun from a second hit ends too.
                self.shrinkTimer = 0;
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
        }
        self.emit(.{ .capsuleCaught = kind });
    }

    fn doMultiball(self: *Game) void {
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
            if (speedOf(vel) < 1) vel = Vec2.init(0, -self.currentBallSpeed());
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
                        if (br.kind != .steel) self.hitBrick(i);
                        dead = true;
                        break;
                    }
                }
                if (!dead and self.boss.active and laserHitsRect(l.pos, self.boss.rect)) {
                    self.damageBoss();
                    dead = true;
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
                    // paddle is no longer immune: first hit shrinks it, a hit
                    // while shrunk stuns it instead.
                    if (self.shrinkTimer > 0) {
                        self.paddleStunTimer = PaddleStunTime;
                    } else {
                        self.shrinkTimer = ShrinkDuration;
                    }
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

        const spd = if (b.phase == 2) BossSpeedPhase2 else BossSpeed;
        b.rect.x += b.dir * spd * dt;
        if (b.rect.x < 0) {
            b.rect.x = 0;
            b.dir = 1;
        } else if (b.rect.x > WorldW - b.rect.w) {
            b.rect.x = WorldW - b.rect.w;
            b.dir = -1;
        }

        if (b.phase == 1 and b.hp * 2 <= b.maxHp) {
            b.phase = 2;
            self.score += PointsPhaseBonus;
            self.emit(.bossPhase);
        }

        b.fireTimer -= dt;
        if (b.fireTimer <= 0) {
            if (self.projectileCount < MaxProjectiles) {
                self.projectiles[self.projectileCount] = .{
                    .pos = .init(b.rect.x + b.rect.w / 2, b.rect.y + b.rect.h),
                    .vel = .init(0, ProjectileSpeed),
                };
                self.projectileCount += 1;
                self.emit(.bossShot);
            }
            b.fireTimer = if (b.phase == 2) BossFireIntervalPhase2 else BossFireInterval;
        }
    }

    fn damageBoss(self: *Game) void {
        if (self.boss.hitCooldown > 0) return;
        self.boss.hp -= 1;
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
            self.score += PointsBossDefeat;
            self.emit(.bossDefeat);
            self.emit(.victory);
            self.highScore = @max(self.highScore, self.score);
            self.phase = .victory;
        }
    }

    fn clearLevel(self: *Game) void {
        const bonus = timeBonusFor(self.levelTime, levels.parTimes[self.levelIndex]);
        self.lastTimeBonus = bonus;
        self.score += PointsLevelClear + bonus;
        self.lastClearScore = self.score;
        self.phase = .levelClear;
        self.emit(.levelClear);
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

fn speed(v: Vec2) f32 {
    return @sqrt(v.x * v.x + v.y * v.y);
}

test "difficulty configs match spec" {
    try testing.expectEqual(diffConfig(.easy), DiffConfig{ .lives = 5, .ballSpeed = 300, .bossHp = 20, .capsuleChance = 0.30 });
    try testing.expectEqual(diffConfig(.normal), DiffConfig{ .lives = 3, .ballSpeed = 380, .bossHp = 30, .capsuleChance = 0.20 });
    try testing.expectEqual(diffConfig(.hard), DiffConfig{ .lives = 1, .ballSpeed = 450, .bossHp = 40, .capsuleChance = 0.10 });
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

test "title menu: up/down switches rows (wrap), left/right changes options (clamp)" {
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

    // down switches to the stage row
    g.update(0.016, .{ .moveY = 1 });
    try testing.expectEqual(@as(u8, 1), g.menuRow);
    g.update(0.016, .{});

    // left/right now changes the stage, clamped at both ends
    g.update(0.016, .{ .moveDir = 1 });
    try testing.expectEqual(@as(usize, 1), g.stage);
    g.update(0.016, .{});
    g.update(0.016, .{ .moveDir = -1 });
    try testing.expectEqual(@as(usize, 0), g.stage);
    g.update(0.016, .{});
    g.update(0.016, .{ .moveDir = -1 });
    try testing.expectEqual(@as(usize, 0), g.stage); // clamped
    g.update(0.016, .{});
    var i: usize = 0;
    while (i < 10) : (i += 1) {
        g.update(0.016, .{ .moveDir = 1 });
        g.update(0.016, .{});
    }
    try testing.expectEqual(@as(usize, 4), g.stage); // clamped at stage 5

    // down again wraps back to the difficulty row
    g.update(0.016, .{ .moveY = 1 });
    try testing.expectEqual(@as(u8, 0), g.menuRow);
    g.update(0.016, .{});
    g.update(0.016, .{ .moveY = -1 });
    try testing.expectEqual(@as(u8, 1), g.menuRow);
}

test "confirm starts a fresh run at the selected stage" {
    var g = Game.init(1);
    g.update(0.016, .{ .moveDir = 1 }); // difficulty row: hard (1 life)
    g.update(0.016, .{});
    g.update(0.016, .{ .moveY = 1 }); // switch to the stage row
    g.update(0.016, .{});
    g.update(0.016, .{ .moveDir = 1 }); // stage 2
    g.update(0.016, .{});
    g.update(0.016, .{ .action = true });
    try testing.expectEqual(Phase.playing, g.phase);
    try testing.expectEqual(@as(usize, 1), g.levelIndex);
    try testing.expectEqual(@as(i64, 0), g.score);
    try testing.expectEqual(@as(i32, 1), g.lives);
    try testing.expectEqual(Difficulty.hard, g.difficulty);
}

test "stage selection persists across title visits" {
    var g = Game.init(1);
    g.update(0.016, .{ .moveY = 1 }); // stage row
    g.update(0.016, .{});
    g.update(0.016, .{ .moveDir = 1 }); // stage 2
    g.update(0.016, .{});
    g.update(0.016, .{ .action = true }); // start at stage 2
    try testing.expectEqual(Phase.playing, g.phase);

    // lose everything to reach game over, then back to the title
    g.lives = 1;
    putBall(&g, 400, 620, 0, 200);
    g.update(0.016, .{});
    try testing.expectEqual(Phase.gameOver, g.phase);
    g.update(0.016, .{ .action = true });
    g.update(0.016, .{});
    try testing.expectEqual(Phase.title, g.phase);
    try testing.expectEqual(@as(usize, 1), g.stage); // pick survived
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
    g.update(0.016, .{ .moveDir = 1 }); // stage change
    try testing.expect(hasEvent(&g, .menuMove));
    g.update(0.016, .{});

    // a clamped change at the end emits nothing
    var i: usize = 0;
    while (i < 10) : (i += 1) {
        g.update(0.016, .{ .moveDir = 1 });
        g.update(0.016, .{});
    }
    g.eventCount = 0;
    g.update(0.016, .{ .moveDir = 1 }); // stage already 4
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
    try testing.expectApproxEqAbs(@as(f32, 380), speed(b.vel), 1.0);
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

test "touch title: selectStage picks the stage, clamped to level count" {
    var g = Game.init(1);
    try testing.expectEqual(@as(usize, 0), g.stage);
    g.update(0.016, .{ .selectStage = 3 });
    try testing.expectEqual(@as(usize, 3), g.stage);
    try testing.expect(hasEvent(&g, .menuMove));
    // Beyond the last level: ignored.
    g.eventCount = 0;
    g.update(0.016, .{ .selectStage = 99 });
    try testing.expectEqual(@as(usize, 3), g.stage);
    try testing.expect(!hasEvent(&g, .menuMove));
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
    g.startLevel(4); // boss level: no level bricks, clean slate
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
    g.startLevel(4);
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
    g.startLevel(4);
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
    g.startLevel(4);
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
    g.startLevel(4);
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

test "ball speeds up every ten bricks and caps at 600" {
    var g = startedGame(1, .normal);
    g.startLevel(4);
    g.bricksDestroyedTotal = 9;
    putBrick(&g, 0, .standard, 7, 3);
    putBall(&g, 400, 210, 0, -380);
    g.update(0.016, .{});
    try testing.expectApproxEqAbs(@as(f32, 380 * 1.08), speed(g.balls[0].vel), 1.0);

    var g2 = startedGame(1, .normal);
    g2.startLevel(4);
    g2.bricksDestroyedTotal = 9;
    putBrick(&g2, 0, .standard, 7, 3);
    putBall(&g2, 400, 210, 0, -590);
    g2.update(0.016, .{});
    try testing.expectApproxEqAbs(@as(f32, 600), speed(g2.balls[0].vel), 0.01);
}

test "capsule catch applies its effect and emits an event" {
    var g = startedGame(1, .normal);
    g.eventCount = 0;
    give(&g, .expand);
    g.update(0.016, .{});
    try testing.expectApproxEqAbs(@as(f32, EffectDuration), g.expandTimer, 0.01);
    try testing.expectApproxEqAbs(@as(f32, PaddleWExpanded), g.paddleRect().w, 0.01);
    try testing.expect(hasEvent(&g, .{ .capsuleCaught = .expand }));
}

test "expand refreshes instead of stacking" {
    var g = startedGame(1, .normal);
    g.expandTimer = 2;
    give(&g, .expand);
    g.update(0.016, .{});
    try testing.expectApproxEqAbs(@as(f32, EffectDuration), g.expandTimer, 0.01);
}

test "slow runs the ball at sixty percent speed" {
    var fast = startedGame(7, .normal);
    fast.startLevel(4);
    putBall(&fast, 100, 500, 0, -300);
    var slow = startedGame(7, .normal);
    slow.startLevel(4);
    slow.slowTimer = EffectDuration;
    putBall(&slow, 100, 500, 0, -300);

    var i: usize = 0;
    while (i < 30) : (i += 1) {
        fast.update(0.016, .{});
        slow.update(0.016, .{});
    }
    const fastDist = 500 - fast.balls[0].pos.y;
    const slowDist = 500 - slow.balls[0].pos.y;
    try testing.expectApproxEqAbs(@as(f32, 0.6), slowDist / fastDist, 0.1);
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
    g2.startLevel(4);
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
    g.startLevel(4);
    putBrick(&g, 0, .standard, 7, 3); // column centered over the paddle
    give(&g, .laser);
    g.update(0.016, .{}); // catch; autofire takes over from here
    var i: usize = 0;
    while (i < 60 and g.bricks[0].alive) : (i += 1) g.update(0.016, .{});
    try testing.expect(!g.bricks[0].alive);
}

test "laser does not tunnel through a brick on a slow frame" {
    var g = startedGame(1, .normal);
    g.startLevel(4);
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
    g.startLevel(4); // boss level: no level bricks, clean slate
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
    g.expandTimer = 5;
    g.laserTimer = 5;
    g.stickyTimer = 5;
    g.eventCount = 0;
    putBall(&g, 400, 620, 0, 200);
    g.update(0.016, .{});
    try testing.expectEqual(@as(i32, 2), g.lives);
    try testing.expectEqual(@as(usize, 1), g.ballCount);
    try testing.expect(g.balls[0].stuck);
    try testing.expectEqual(@as(f32, 0), g.expandTimer);
    try testing.expectEqual(@as(f32, 0), g.laserTimer);
    try testing.expectEqual(@as(f32, 0), g.stickyTimer);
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

test "boss activates on level five with difficulty hp" {
    var g = startedGame(1, .normal);
    g.startLevel(4);
    try testing.expect(g.boss.active);
    try testing.expectEqual(diffConfig(.normal).bossHp, g.boss.hp);
    try testing.expectEqual(diffConfig(.normal).bossHp, g.boss.maxHp);
}

test "ball damages the boss with a hit cooldown" {
    var g = startedGame(1, .normal);
    g.startLevel(4);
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
    g.startLevel(4);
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
    g.startLevel(4);
    g.eventCount = 0;
    g.boss.fireTimer = 0.01;
    g.update(0.016, .{});
    try testing.expect(g.projectileCount >= 1);
    try testing.expect(hasEvent(&g, .bossShot));
}

test "projectile knocks the ball back without losing it" {
    var g = startedGame(1, .normal);
    g.startLevel(4);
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
    g.startLevel(4);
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
    g.startLevel(4);
    g.boss.hp = 30; // decoupled from the difficulty hp tuning
    var i: usize = 0;
    while (g.boss.hp > 0 and i < 100) : (i += 1) {
        g.boss.hitCooldown = 0;
        g.damageBoss();
    }
    try testing.expect(g.boss.hp <= 0);
    // 20% drop chance over 30 hits (seeded RNG): at least one capsule dropped
    try testing.expect(g.capsuleCount >= 1);
}

test "boss shot shrinks the paddle; hit while shrunk stuns it" {
    var g = startedGame(1, .normal);
    g.startLevel(4);
    // first hit: paddle shrinks
    g.projectiles[0] = .{ .pos = .init(g.paddleX + 50, 562), .vel = .init(0, ProjectileSpeed) };
    g.projectileCount = 1;
    g.update(0.016, .{});
    try testing.expectEqual(@as(usize, 0), g.projectileCount);
    try testing.expectApproxEqAbs(@as(f32, ShrinkDuration), g.shrinkTimer, 0.02);
    try testing.expectApproxEqAbs(@as(f32, PaddleWShrunk), g.paddleRect().w, 0.01);

    // hit while shrunk: stun instead of re-shrinking
    g.projectiles[0] = .{ .pos = .init(g.paddleX + 30, 562), .vel = .init(0, ProjectileSpeed) };
    g.projectileCount = 1;
    g.update(0.016, .{});
    try testing.expectApproxEqAbs(@as(f32, PaddleStunTime), g.paddleStunTimer, 0.02);

    // stunned paddle ignores movement
    const x0 = g.paddleX;
    g.update(0.016, .{ .moveDir = 1 });
    try testing.expectEqual(x0, g.paddleX);
}

test "shrink overrides expand and expires" {
    var g = startedGame(1, .normal);
    g.startLevel(4);
    g.expandTimer = 5;
    g.projectiles[0] = .{ .pos = .init(g.paddleX + 80, 562), .vel = .init(0, ProjectileSpeed) };
    g.projectileCount = 1;
    g.update(0.016, .{});
    try testing.expectApproxEqAbs(@as(f32, PaddleWShrunk), g.paddleRect().w, 0.01);
    // shrink expires back to the expanded width
    g.shrinkTimer = 0.01;
    g.update(0.016, .{});
    try testing.expectApproxEqAbs(@as(f32, PaddleWExpanded), g.paddleRect().w, 0.01);
}

test "expand cancels the shrink and stun penalty" {
    var g = startedGame(1, .normal);
    g.startLevel(4);
    // boss shot: paddle shrinks, then a second shot stuns it
    g.projectiles[0] = .{ .pos = .init(g.paddleX + 30, 562), .vel = .init(0, ProjectileSpeed) };
    g.projectileCount = 1;
    g.update(0.016, .{});
    try testing.expectApproxEqAbs(@as(f32, ShrinkDuration), g.shrinkTimer, 0.02);
    g.projectiles[0] = .{ .pos = .init(g.paddleX + 30, 562), .vel = .init(0, ProjectileSpeed) };
    g.projectileCount = 1;
    g.update(0.016, .{});
    try testing.expect(g.paddleStunTimer > 0);

    // catching Expand lifts the penalty immediately
    give(&g, .expand);
    g.update(0.016, .{});
    try testing.expectEqual(@as(f32, 0), g.shrinkTimer);
    try testing.expectEqual(@as(f32, 0), g.paddleStunTimer);
    try testing.expectApproxEqAbs(@as(f32, PaddleWExpanded), g.paddleRect().w, 0.01);
}

test "boss defeat wins the game" {
    var g = startedGame(1, .normal);
    g.startLevel(4);
    g.boss.hp = 1;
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
    // brick levels rotate through the three level themes
    try testing.expectEqual(Track.level1, trackFor(.playing, 0, false));
    try testing.expectEqual(Track.level2, trackFor(.playing, 1, false));
    try testing.expectEqual(Track.level3, trackFor(.playing, 2, false));
    try testing.expectEqual(Track.level1, trackFor(.playing, 3, false));
    // level clear keeps the current level's track
    try testing.expectEqual(Track.level2, trackFor(.levelClear, 1, false));
}

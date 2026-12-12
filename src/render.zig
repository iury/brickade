//! SNES-vibe renderer: vivid palette, glow, particles, screen shake,
//! hit-flash, glowing ball trails, animated boss, starfield. See SPEC.md.

const std = @import("std");
const builtin = @import("builtin");
const rl = @import("raylib");
const gmod = @import("game.zig");
const levels = @import("levels.zig");
const touchui = @import("touchui.zig");

/// The fullscreen button needs the emscripten JS interop (web/fullscreen.js),
/// so it only exists in wasm builds.
const isWasm = builtin.target.os.tag == .emscripten;

const Game = gmod.Game;
const Event = gmod.Event;
const Vec2 = gmod.Vec2;

// ---------------------------------------------------------------- palette

fn c(hex: u32) rl.Color {
    return .{
        .r = @truncate(hex >> 16),
        .g = @truncate(hex >> 8),
        .b = @truncate(hex),
        .a = 255,
    };
}

const col = struct {
    const bgTop = c(0x0d0a1a);
    const bgBot = c(0x241636);
    const star = c(0x8f9bd4);
    const paddle = c(0x3ec6ff);
    const paddleHi = c(0xd8f6ff);
    const paddleLaser = c(0xff5a5a);
    const paddleSticky = c(0x5aff8a);
    const ballCore = c(0xffffff);
    const ballGlow = c(0x7fd4ff);
    const trailSlow = c(0x5a7fff);
    const trailFire = c(0xff8a3c);
    const laser = c(0xff4040);
    const projectile = c(0xffa020);
    const hud = c(0xf2f2ff);
    const hudDim = c(0x8a8ab0);
    const gold = c(0xffd028);
    const bumper = c(0xff2d95);
    const bossBody = c(0x9a54e6);
    const bossBody2 = c(0xe6405a);
    const bossDark = c(0x4a2470);
};

/// Standard brick colors cycle by row (vivid 16-bit ramp).
const rowColors = [8]rl.Color{
    c(0xff4747), // red
    c(0xff9440), // orange
    c(0xffd028), // gold
    c(0x4ce05c), // green
    c(0x3ec6ff), // sky
    c(0x5a7fff), // blue
    c(0xc06aff), // purple
    c(0xff6ad0), // pink
};

fn powerColor(p: gmod.PowerUp) rl.Color {
    return switch (p) {
        .expand => c(0x3ec6ff),
        .slow => c(0x5a7fff),
        .laser => c(0xff5a5a),
        .sticky => c(0x5aff8a),
        .multiball => c(0xffd028),
        .life => c(0xff6ad0),
        .fireball => c(0xff8a3c),
        // curses: dark shades of one family, each distinguishable
        .inverted => c(0xc23b4a),
        .overdrive => c(0xb85a28),
        .paddleShrink => c(0x9a3a68),
        .chaos => c(0x9a3a7a),
        .gamble => c(0xc06aff),
    };
}

/// Capsule letters for the kinds that draw letters. Curses draw skulls
/// (drawSkull) and the HUD bars pass their own letters, so curses never
/// reach this function.
fn powerLetter(p: gmod.PowerUp) [:0]const u8 {
    return switch (p) {
        .expand => "E",
        .slow => "S",
        .laser => "L",
        .sticky => "B",
        .multiball => "M",
        .life => "1",
        .fireball => "F",
        .gamble => "?",
        else => unreachable,
    };
}

fn fi(v: f32) i32 {
    return @intFromFloat(v);
}

/// Small skull icon for curse capsules ("dark-red skull pill", plan M1).
fn drawSkull(cx: f32, cy: f32) void {
    const bone = col.ballCore;
    rl.drawCircleV(.{ .x = cx, .y = cy - 1 }, 4.5, bone);
    rl.drawRectangleV(.{ .x = cx - 3, .y = cy + 1.5 }, .{ .x = 6, .y = 4 }, bone);
    const eye = col.bgTop;
    rl.drawCircleV(.{ .x = cx - 1.9, .y = cy - 1.5 }, 1.3, eye);
    rl.drawCircleV(.{ .x = cx + 1.9, .y = cy - 1.5 }, 1.3, eye);
}

fn toVec(v: Vec2) rl.Vector2 {
    return .{ .x = v.x, .y = v.y };
}

/// The rect boss-hit effects should burst at: the live boss, or the first
/// living mini once the splitter has divided.
fn bossTargetRect(g: *const Game) gmod.Rect {
    if (g.boss.active) return g.boss.rect;
    for (g.minis[0..g.miniCount]) |m| {
        if (m.alive) return m.rect;
    }
    return g.boss.rect;
}

/// A soft beam of light: quad segments from (ax, ay) along (dx, dy) for `len`
/// pixels and `width` wide, fading from alpha0 to alpha1. The dive trail uses
/// it, rotated to the locked dive direction.
fn drawBeam(
    ax: f32,
    ay: f32,
    dx: f32,
    dy: f32,
    len: f32,
    width: f32,
    beamCol: rl.Color,
    alpha0: f32,
    alpha1: f32,
) void {
    const l = @max(0.001, @sqrt(dx * dx + dy * dy));
    const ux = dx / l;
    const uy = dy / l;
    const hw = width / 2;
    const px = -uy * hw; // perpendicular half-width
    const py = ux * hw;
    const steps: f32 = 6;
    var i: f32 = 0;
    while (i < steps) : (i += 1) {
        const t0 = i / steps;
        const t1 = (i + 1) / steps;
        const a = alpha0 + (alpha1 - alpha0) * (t0 + t1) / 2;
        const x0 = ax + ux * len * t0;
        const y0 = ay + uy * len * t0;
        const x1 = ax + ux * len * t1;
        const y1 = ay + uy * len * t1;
        const segCol = beamCol.fade(a);
        // Counter-clockwise vertex order: raylib culls clockwise triangles.
        rl.drawTriangle(
            .{ .x = x0 + px, .y = y0 + py },
            .{ .x = x1 + px, .y = y1 + py },
            .{ .x = x0 - px, .y = y0 - py },
            segCol,
        );
        rl.drawTriangle(
            .{ .x = x1 + px, .y = y1 + py },
            .{ .x = x1 - px, .y = y1 - py },
            .{ .x = x0 - px, .y = y0 - py },
            segCol,
        );
    }
}

fn fmtZ(buf: []u8, comptime f: []const u8, args: anytype) [:0]const u8 {
    return std.mem.printSentinel(buf, f, args, 0) catch "";
}

// ---------------------------------------------------------------- particles

const MaxParticles = 512;
const TrailLen = 14;

const Particle = struct {
    x: f32,
    y: f32,
    vx: f32,
    vy: f32,
    life: f32,
    maxLife: f32,
    size: f32,
    color: rl.Color,
    gravity: f32,
};

// ---------------------------------------------------------------- renderer

/// Convert a touchui layout rect (world coords) to a raylib rectangle. The
/// touch layout lives in touchui.zig so hit areas and pixels share one source.
fn toRl(r: touchui.Rect) rl.Rectangle {
    return .{ .x = r.x, .y = r.y, .width = r.w, .height = r.h };
}

/// Scale that fits the 800x600 world into a screen of the given size.
pub fn fitZoom(screenW: i32, screenH: i32) f32 {
    const sw: f32 = @floatFromInt(screenW);
    const sh: f32 = @floatFromInt(screenH);
    return @min(sw / gmod.WorldW, sh / gmod.WorldH);
}

/// Map screen pixels to world coordinates through the same fit camera
/// used by Renderer.draw() — the inverse of the camera transform, for
/// touch input.
pub fn screenToWorld(sx: f32, sy: f32, screenW: i32, screenH: i32) Vec2 {
    const zoom = fitZoom(screenW, screenH);
    const sw: f32 = @floatFromInt(screenW);
    const sh: f32 = @floatFromInt(screenH);
    return .{
        .x = (sx - sw / 2) / zoom + gmod.WorldW / 2,
        .y = (sy - sh / 2) / zoom + gmod.WorldH / 2,
    };
}

pub const Renderer = struct {
    time: f32 = 0,
    particles: [MaxParticles]Particle = undefined,
    particleCount: usize = 0,
    shake: f32 = 0,
    flash: f32 = 0,
    flashColor: rl.Color = col.ballCore,
    starsX: [72]f32 = undefined,
    starsY: [72]f32 = undefined,
    starsP: [72]f32 = undefined,
    trails: [gmod.MaxBalls][TrailLen]Vec2 = undefined,
    trailLen: [gmod.MaxBalls]usize = .{ 0, 0, 0, 0, 0, 0 },
    prevAlive: [levels.MAX_BRICKS]bool = undefined,
    prevLevel: usize = 0,
    prng: std.Random.DefaultPrng = undefined,
    touchActive: bool = false, // set once touch input is seen (shows the touch UI)
    touchMoveLeft: bool = false, // movement tile held (brightens the overlay)
    touchMoveRight: bool = false,

    pub fn init() Renderer {
        var self = Renderer{ .prng = std.Random.DefaultPrng.init(0xC0FFEE) };
        var r = self.prng.random();
        for (&self.starsX, &self.starsY, &self.starsP) |*x, *y, *p| {
            x.* = r.float(f32) * gmod.WorldW;
            y.* = r.float(f32) * gmod.WorldH;
            p.* = r.float(f32) * std.math.tau;
        }
        return self;
    }

    // ------------------------------------------------------------ effects

    fn spawn(self: *Renderer, x: f32, y: f32, vx: f32, vy: f32, life: f32, size: f32, color: rl.Color, gravity: f32) void {
        if (self.particleCount >= MaxParticles) return;
        self.particles[self.particleCount] = .{
            .x = x,
            .y = y,
            .vx = vx,
            .vy = vy,
            .life = life,
            .maxLife = life,
            .size = size,
            .color = color,
            .gravity = gravity,
        };
        self.particleCount += 1;
    }

    fn burst(self: *Renderer, x: f32, y: f32, n: f32, speed: f32, life: f32, size: f32, color: rl.Color, gravity: f32) void {
        var r = self.prng.random();
        var i: f32 = 0;
        while (i < n) : (i += 1) {
            const a = r.float(f32) * std.math.tau;
            const s = speed * (0.4 + 0.6 * r.float(f32));
            self.spawn(x, y, @cos(a) * s, @sin(a) * s, life * (0.6 + 0.4 * r.float(f32)), size, color, gravity);
        }
    }

    pub fn addShake(self: *Renderer, amount: f32) void {
        self.shake = @min(18, self.shake + amount);
    }

    fn addFlash(self: *Renderer, amount: f32, color: rl.Color) void {
        if (amount > self.flash) {
            self.flash = @min(1, amount);
            self.flashColor = color;
        }
    }

    // ------------------------------------------------------------ update

    pub fn update(self: *Renderer, dt: f32, g: *const Game, events: []const Event) void {
        self.time += dt;

        // particles physics
        var i: usize = 0;
        while (i < self.particleCount) {
            const p = &self.particles[i];
            p.x += p.vx * dt;
            p.y += p.vy * dt;
            p.vy += p.gravity * dt;
            p.life -= dt;
            if (p.life <= 0) {
                self.particleCount -= 1;
                self.particles[i] = self.particles[self.particleCount];
                continue;
            }
            i += 1;
        }

        // decay shake/flash
        self.shake = @max(0, self.shake - dt * (10 + self.shake * 4));
        self.flash = @max(0, self.flash - dt * 2.5);

        // ball trails; a ball stuck on the paddle keeps no trail, so its
        // existing trail drains away instead of stacking up under it.
        for (0..gmod.MaxBalls) |b| {
            if (b < g.ballCount and !g.balls[b].stuck) {
                const pos = g.balls[b].pos;
                var j: usize = TrailLen - 1;
                while (j > 0) : (j -= 1) {
                    self.trails[b][j] = self.trails[b][j - 1];
                }
                self.trails[b][0] = pos;
                if (self.trailLen[b] < TrailLen) self.trailLen[b] += 1;
            } else if (self.trailLen[b] > 0) {
                self.trailLen[b] -= 1;
            }
        }

        // brick death bursts (diff alive snapshot)
        const levelChanged = g.levelIndex != self.prevLevel;
        for (0..g.brickCount) |bi| {
            const alive = g.bricks[bi].alive;
            if (self.prevAlive[bi] and !alive and !levelChanged) {
                const r = g.bricks[bi].rect;
                const cx = r.x + r.w / 2;
                const cy = r.y + r.h / 2;
                const color = brickColor(g.bricks[bi]);
                if (g.bricks[bi].kind == .explosive) {
                    self.burst(cx, cy, 26, 260, 0.6, 4, col.projectile, 300);
                    self.burst(cx, cy, 14, 160, 0.5, 3, col.gold, 200);
                    self.addShake(7);
                    self.addFlash(0.18, col.projectile);
                } else {
                    self.burst(cx, cy, 12, 170, 0.45, 3, color, 350);
                    self.addShake(1.5);
                }
            }
            self.prevAlive[bi] = alive;
        }
        self.prevLevel = g.levelIndex;

        // event-driven effects
        for (events) |ev| switch (ev) {
            .paddleBounce, .wallBounce => {
                if (g.ballCount > 0) {
                    const b = g.balls[0].pos;
                    self.burst(b.x, b.y, 4, 90, 0.25, 2, col.ballGlow, 0);
                }
            },
            .bumperBounce => |pos| {
                self.burst(pos.x, pos.y, 8, 150, 0.3, 2, col.bumper, 0);
            },
            .capsuleCaught => |p| {
                const pr = g.paddleRect();
                self.burst(pr.x + pr.w / 2, gmod.PaddleY, 18, 150, 0.5, 3, powerColor(p), -50);
                self.addFlash(0.12, powerColor(p));
            },
            .ballLost => {
                const px = g.paddleX + gmod.PaddleW / 2;
                self.burst(px, gmod.PaddleY + 20, 22, 200, 0.6, 3, col.laser, 250);
                self.addShake(8);
                self.addFlash(0.25, col.laser);
            },
            .bossHit => {
                const b = bossTargetRect(g);
                self.burst(b.x + b.w / 2, b.y + b.h / 2, 10, 180, 0.4, 3, col.bossBody2, 150);
                self.addShake(5);
                self.addFlash(0.12, col.ballCore);
            },
            .bossPhase => {
                self.addShake(12);
                self.addFlash(0.4, col.bossBody2);
            },
            .bossDefeat => {
                const b = bossTargetRect(g);
                self.burst(b.x + b.w / 2, b.y + b.h / 2, 60, 320, 0.9, 5, col.bossBody, 200);
                self.burst(b.x + b.w / 2, b.y + b.h / 2, 40, 220, 0.8, 4, col.gold, 150);
                self.addShake(18);
                self.addFlash(0.7, col.ballCore);
            },
            // M5 boss mechanics: telegraph warning, ghost shimmer, split burst
            .bossCharge => {
                const b = bossTargetRect(g);
                self.addShake(4);
                self.addFlash(0.15, col.laser);
                self.burst(b.x + b.w / 2, b.y + b.h, 10, 120, 0.35, 2, col.laser, 120);
            },
            .bossGhost => {
                const b = bossTargetRect(g);
                self.burst(b.x + b.w / 2, b.y + b.h / 2, 14, 110, 0.45, 2, col.star, 60);
            },
            .bossSplit => {
                const b = g.boss.rect;
                self.burst(b.x + b.w / 2, b.y + b.h / 2, 44, 280, 0.7, 4, col.bossBody, 180);
                self.burst(b.x + b.w / 2, b.y + b.h / 2, 26, 200, 0.6, 3, col.gold, 120);
                self.addShake(14);
                self.addFlash(0.5, col.bossBody2);
            },
            .miniDefeat => |pos| {
                // A mini bursts where it stood — the boss-defeat language,
                // scaled down to one of two bodies.
                self.burst(pos.x, pos.y, 40, 260, 0.7, 4, col.bossBody, 180);
                self.burst(pos.x, pos.y, 24, 190, 0.55, 3, col.gold, 150);
                self.addShake(10);
                self.addFlash(0.35, col.ballCore);
            },
            .levelClear => self.addFlash(0.3, col.gold),
            .victory => {
                self.addFlash(0.5, col.gold);
                self.addShake(10);
            },
            else => {},
        };

        // victory fireworks
        if (g.phase == .victory and self.prng.random().float(f32) < dt * 3) {
            const r = self.prng.random();
            const colors = [4]rl.Color{ col.gold, col.paddleLaser, col.paddleSticky, col.paddle };
            self.burst(
                100 + r.float(f32) * 600,
                80 + r.float(f32) * 250,
                24,
                200,
                0.8,
                3,
                colors[r.intRangeAtMost(usize, 0, 3)],
                120,
            );
        }
    }

    // ------------------------------------------------------------ draw

    pub fn draw(self: *const Renderer, g: *const Game) void {
        // Fit the fixed 800x600 world to the current screen: centered,
        // letterboxed. On an exactly 800x600 screen this is the identity
        // transform; smaller screens (phones) scale down, larger ones up.
        const sw = rl.getScreenWidth();
        const sh = rl.getScreenHeight();
        const zoom = fitZoom(sw, sh);
        const swf: f32 = @floatFromInt(sw);
        const shf: f32 = @floatFromInt(sh);

        // background gradient + starfield
        rl.clearBackground(col.bgTop);
        rl.drawRectangleGradientV(0, 0, sw, sh, col.bgTop, col.bgBot);

        const sx = self.shake * @sin(self.time * 91.7) * zoom;
        const sy = self.shake * @sin(self.time * 47.3 + 2.1) * zoom;
        const cam = rl.Camera2D{
            .offset = .{ .x = swf / 2 + sx, .y = shf / 2 + sy },
            .target = .{ .x = 400, .y = 300 },
            .rotation = 0,
            .zoom = zoom,
        };
        cam.begin();
        self.drawStars();
        switch (g.phase) {
            .title => self.drawTitle(g),
            .stageSelect => self.drawStageSelect(g),
            else => {
                self.drawWorld(g);
                self.drawHud(g);
                self.drawOverlays(g);
            },
        }
        self.drawParticles();
        // Touch UI once touch input has been seen: the on-screen pause
        // button, the fullscreen button (wasm, non-playing screens), and the
        // hold-to-steer movement overlay during play.
        if (self.touchActive) {
            if (g.phase == .playing or g.phase == .paused) self.drawPauseButton();
            if (isWasm and g.phase != .playing) self.drawFullscreenButton();
            if (g.phase == .playing) self.drawMoveOverlay();
        }
        rl.endMode2D();

        // hit-flash overlay (screen space)
        if (self.flash > 0.01) {
            rl.drawRectangle(0, 0, sw, sh, self.flashColor.fade(self.flash * 0.55));
        }
    }

    /// Prompt verb matched to the input device: "TAP" once touch input has
    /// been seen, the keyboard hint otherwise.
    fn prompt(self: *const Renderer, buf: []u8, tail: []const u8) [:0]const u8 {
        if (self.touchActive) return fmtZ(buf, "TAP {s}", .{tail});
        return fmtZ(buf, "PRESS SPACE {s}", .{tail});
    }

    fn drawPauseButton(self: *const Renderer) void {
        _ = self;
        const r = toRl(touchui.pauseButton);
        rl.drawRectangleRounded(r, 0.25, 12, col.hudDim.fade(0.22));
        const cx = r.x + r.width / 2;
        const cy = r.y + r.height / 2;
        const dim = col.hudDim.fade(0.85);
        rl.drawRectangle(@intFromFloat(cx - 8), @intFromFloat(cy - 10), 5, 20, dim);
        rl.drawRectangle(@intFromFloat(cx + 3), @intFromFloat(cy - 10), 5, 20, dim);
    }

    /// Fullscreen toggle button: same visual language as the pause button
    /// (dim rounded tile) with a four-corner-brackets glyph. Tapping it
    /// enters/exits fullscreen — the JS side (web/fullscreen.js) picks the
    /// native or CSS path per platform.
    fn drawFullscreenButton(self: *const Renderer) void {
        _ = self;
        const r = toRl(touchui.fullscreenButton);
        rl.drawRectangleRounded(r, 0.25, 12, col.hudDim.fade(0.22));
        const dim = col.hudDim.fade(0.85);
        const pad: f32 = 9; // inset of the glyph from the tile edge
        const arm: f32 = 9; // length of each bracket arm
        const th: f32 = 3; // bracket thickness
        const x0 = r.x + pad;
        const y0 = r.y + pad;
        const x1 = r.x + r.width - pad;
        const y1 = r.y + r.height - pad;
        // top-left corner
        rl.drawRectangle(@intFromFloat(x0), @intFromFloat(y0), @intFromFloat(arm), @intFromFloat(th), dim);
        rl.drawRectangle(@intFromFloat(x0), @intFromFloat(y0), @intFromFloat(th), @intFromFloat(arm), dim);
        // top-right corner
        rl.drawRectangle(@intFromFloat(x1 - arm), @intFromFloat(y0), @intFromFloat(arm), @intFromFloat(th), dim);
        rl.drawRectangle(@intFromFloat(x1 - th), @intFromFloat(y0), @intFromFloat(th), @intFromFloat(arm), dim);
        // bottom-left corner
        rl.drawRectangle(@intFromFloat(x0), @intFromFloat(y1 - th), @intFromFloat(arm), @intFromFloat(th), dim);
        rl.drawRectangle(@intFromFloat(x0), @intFromFloat(y1 - arm), @intFromFloat(th), @intFromFloat(arm), dim);
        // bottom-right corner
        rl.drawRectangle(@intFromFloat(x1 - arm), @intFromFloat(y1 - th), @intFromFloat(arm), @intFromFloat(th), dim);
        rl.drawRectangle(@intFromFloat(x1 - th), @intFromFloat(y1 - arm), @intFromFloat(th), @intFromFloat(arm), dim);
    }

    /// Hold-to-steer movement overlay: two dim tiles in the bottom corners
    /// with triangle arrows, drawn only during play on touch devices. A held
    /// tile brightens so the player gets press feedback.
    fn drawMoveOverlay(self: *const Renderer) void {
        self.drawMoveTile(touchui.moveLeft, self.touchMoveLeft, true);
        self.drawMoveTile(touchui.moveRight, self.touchMoveRight, false);
    }

    fn drawMoveTile(self: *const Renderer, r: touchui.Rect, pressed: bool, isLeft: bool) void {
        _ = self;
        const rr = toRl(r);
        // Same dim rounded tile as the pause button; brighter while held.
        rl.drawRectangleRounded(rr, 0.22, 12, if (pressed) col.paddle.fade(0.45) else col.hudDim.fade(0.22));
        if (pressed) rl.drawRectangleRoundedLines(rr, 0.22, 12, col.paddleHi.fade(0.85));
        const glyph = if (pressed) col.ballCore else col.hudDim.fade(0.9);
        const cx: f32 = r.x + r.w / 2;
        const cy: f32 = r.y + r.h / 2;
        const s: f32 = 16; // arrow half-height
        // Solid triangle arrow (the default font has no reliable glyph).
        // NOTE: raylib's DrawTriangle requires counter-clockwise winding;
        // a clockwise triangle silently disappears (raylib 6.x QUADS path).
        if (isLeft) {
            rl.drawTriangle(
                .{ .x = cx - s, .y = cy },
                .{ .x = cx + s * 0.7, .y = cy + s },
                .{ .x = cx + s * 0.7, .y = cy - s },
                glyph,
            );
        } else {
            rl.drawTriangle(
                .{ .x = cx + s, .y = cy },
                .{ .x = cx - s * 0.7, .y = cy - s },
                .{ .x = cx - s * 0.7, .y = cy + s },
                glyph,
            );
        }
    }

    fn drawStars(self: *const Renderer) void {
        for (self.starsX, self.starsY, self.starsP) |x, y, p| {
            const tw = 0.35 + 0.3 * @sin(self.time * 1.5 + p);
            rl.drawCircleV(.{ .x = x, .y = y }, 1.2, col.star.fade(tw));
        }
    }

    fn drawParticles(self: *const Renderer) void {
        for (self.particles[0..self.particleCount]) |p| {
            const a = p.life / p.maxLife;
            rl.drawCircleV(.{ .x = p.x, .y = p.y }, @max(0.5, p.size * a), p.color.fade(a));
        }
    }

    fn brickColor(brick: gmod.Brick) rl.Color {
        return switch (brick.kind) {
            .standard => rowColors[brick.row % 8],
            .tough => if (brick.hp >= 2) c(0x28e0c8) else c(0x1a8a7a),
            .steel => c(0x9aa0b4),
            .explosive => c(0xff7020),
            // Lime and pale gold sit outside the row ramp (row 4 is sky, row 2
            // is gold) so these never read as ordinary bricks.
            .moving => c(0xb8ff40),
            .gift => c(0xfff0a0),
            .bumper => col.bumper,
        };
    }

    /// One brick as a two-tone rounded tile: a bright cap over a dark base,
    /// which reads as depth without a gradient primitive. raylib's roundness
    /// is a fraction where radius = min(w,h)*roundness/2, so ~0.4 gives the
    /// ~4 px corners we want on these tiles.
    fn drawBrickTile(vr: rl.Rectangle, base: rl.Color, capBright: f32) void {
        rl.drawRectangleRounded(vr, 0.36, 8, base.brightness(-0.3));
        rl.drawRectangleRounded(.{ .x = vr.x, .y = vr.y, .width = vr.width, .height = vr.height - 4 }, 0.44, 8, base.brightness(capBright));
    }

    fn drawWorld(self: *const Renderer, g: *const Game) void {
        // bricks: each one a separate rounded tile inset 1 px per side, so
        // same-row neighbors never blend into a band. Collision rects stay
        // full size; only the drawing is inset.
        for (g.bricks[0..g.brickCount]) |b| {
            if (!b.alive) continue;
            if (b.kind == .bumper) {
                // Glowing ring: a soft pulsing halo plus two concentric
                // rings. The collision shape is a circle of BumperRadius
                // centered in the cell (see game.stepBallCollide).
                const center = toVec(.init(b.rect.x + b.rect.w / 2, b.rect.y + b.rect.h / 2));
                const pulse = 0.5 + 0.5 * @sin(self.time * 6);
                rl.drawCircleGradient(center, gmod.BumperRadius + 8, col.bumper.fade(0.30 + 0.25 * pulse), col.bumper.fade(0));
                rl.drawCircleLinesV(center, gmod.BumperRadius, col.bumper);
                rl.drawCircleLinesV(center, gmod.BumperRadius - 5, col.bumper.brightness(0.55));
                continue;
            }
            const vr = rl.Rectangle{ .x = b.rect.x + 1, .y = b.rect.y + 1, .width = b.rect.w - 2, .height = b.rect.h - 2 };
            const base = brickColor(b);
            if (b.kind == .explosive) {
                const pulse = 0.5 + 0.5 * @sin(self.time * 7);
                const glow = rl.Rectangle{ .x = b.rect.x, .y = b.rect.y, .width = b.rect.w, .height = b.rect.h };
                rl.drawRectangleRounded(glow, 0.25, 6, base.fade(0.25 + 0.2 * pulse));
                drawBrickTile(vr, base, 0.05 + 0.35 * pulse);
            } else if (b.kind == .steel) {
                drawBrickTile(vr, base, 0.35);
                rl.drawRectangleRoundedLines(vr, 0.36, 8, base.brightness(0.45));
            } else {
                drawBrickTile(vr, base, 0.3);
                // glossy top highlight (SNES shine)
                rl.drawRectangleRounded(.{ .x = vr.x + 3, .y = vr.y + 2, .width = vr.width - 6, .height = 4 }, 1.0, 8, col.ballCore.fade(0.5));
                if (b.kind == .tough and b.hp == 1) {
                    // cracks
                    const cx = vr.x + vr.width / 2;
                    rl.drawLineEx(.{ .x = cx - 12, .y = vr.y + 3 }, .{ .x = cx + 4, .y = vr.y + vr.height - 3 }, 2, col.bgTop.fade(0.8));
                    rl.drawLineEx(.{ .x = cx + 14, .y = vr.y + 5 }, .{ .x = cx - 2, .y = vr.y + vr.height - 5 }, 2, col.bgTop.fade(0.8));
                }
            }
        }

        // capsules
        for (g.capsules[0..g.capsuleCount]) |cap| {
            const pc = powerColor(cap.kind);
            const rect = rl.Rectangle{ .x = cap.pos.x - 18, .y = cap.pos.y - 8, .width = 36, .height = 16 };
            rl.drawRectangleRounded(rect, 0.5, 8, pc.fade(0.35));
            rl.drawRectangleRoundedLines(rect, 0.5, 8, pc);
            switch (cap.kind) {
                .inverted, .overdrive, .paddleShrink, .chaos => drawSkull(cap.pos.x, cap.pos.y),
                else => {
                    const letter = powerLetter(cap.kind);
                    const w = rl.measureText(letter, 14);
                    rl.drawText(letter, fi(cap.pos.x - @as(f32, @floatFromInt(w)) / 2), fi(cap.pos.y - 7), 14, col.ballCore);
                },
            }
        }

        // lasers
        for (g.lasers[0..g.laserCount]) |l| {
            rl.drawRectangleV(.{ .x = l.pos.x - gmod.LaserHalfWidth, .y = l.pos.y - 8 }, .{ .x = gmod.LaserHalfWidth * 2, .y = 14 }, col.laser.fade(0.4));
            rl.drawRectangleV(.{ .x = l.pos.x - 1, .y = l.pos.y - 6 }, .{ .x = 2, .y = 10 }, col.ballCore);
        }

        // boss projectiles
        for (g.projectiles[0..g.projectileCount]) |p| {
            rl.drawCircleGradient(toVec(p.pos), gmod.ProjectileRadius * 2.4, col.projectile.fade(0.5), col.projectile.fade(0));
            rl.drawCircleV(toVec(p.pos), gmod.ProjectileRadius, col.projectile);
            rl.drawCircleV(toVec(p.pos), gmod.ProjectileRadius * 0.45, col.gold);
        }

        // boss; gone once defeated (hp <= 0 — the bossDefeat explosion takes
        // its place) or on victory
        if (g.boss.active and g.boss.hp > 0 and g.phase != .victory) self.drawBoss(g);
        // splitter minis
        if (g.miniCount > 0 and g.phase != .victory) self.drawMinis(g);

        // paddle; gone on game over, where the ballLost explosion takes its place
        if (g.phase != .gameOver) {
            const pr = g.paddleRect();
            const padRect = rl.Rectangle{ .x = pr.x, .y = pr.y, .width = pr.w, .height = pr.h };
            const padColor = if (g.paddleStunTimer > 0)
                // stunned by a boss shot: flash white so the player sees why it won't move
                if (@sin(self.time * 30) > 0) col.ballCore else col.paddle
            else if (g.laserTimer > 0) col.paddleLaser else if (g.stickyTimer > 0) col.paddleSticky else col.paddle;
            rl.drawRectangleRounded(padRect, 0.5, 8, padColor.fade(0.3)); // glow halo
            // capsule body: vertical-gradient core with round end caps
            const capR = pr.h / 2;
            const capColor = rl.colorLerp(col.paddleHi, padColor, 0.5);
            rl.drawRectangleGradientV(fi(pr.x + capR), fi(pr.y), fi(pr.w - 2 * capR), fi(pr.h), col.paddleHi, padColor);
            rl.drawCircleV(.{ .x = pr.x + capR, .y = pr.y + capR }, capR, capColor);
            rl.drawCircleV(.{ .x = pr.x + pr.w - capR, .y = pr.y + capR }, capR, capColor);
            rl.drawRectangle(fi(pr.x) + 3, fi(pr.y) + 2, fi(pr.w) - 6, 3, col.ballCore.fade(0.7));
        }

        // balls + trails
        for (g.balls[0..g.ballCount], 0..) |ball, bi| {
            // Fireball: the trail burns orange and the glow swells.
            const fire = g.fireballTimer > 0;
            const trailCol = if (fire) col.trailFire else if (g.slowTimer > 0) col.trailSlow else col.ballGlow;
            var j: usize = 1;
            while (j < self.trailLen[bi]) : (j += 1) {
                const t = self.trails[bi][j];
                const a = (1.0 - @as(f32, @floatFromInt(j)) / @as(f32, @floatFromInt(TrailLen))) * 0.5;
                rl.drawCircleV(toVec(t), @max(1, ball.radius * (1.0 - @as(f32, @floatFromInt(j)) / @as(f32, @floatFromInt(TrailLen)))), trailCol.fade(a));
            }
            const stunned = ball.stunTimer > 0;
            const flash = stunned and @sin(self.time * 40) > 0;
            const glowCol = if (fire) col.trailFire else col.ballGlow;
            const glowR = if (fire) ball.radius * 3.6 else ball.radius * 3.0;
            rl.drawCircleGradient(toVec(ball.pos), glowR, glowCol.fade(0.35), glowCol.fade(0));
            rl.drawCircleV(toVec(ball.pos), ball.radius, if (flash) col.laser else col.ballCore);
            rl.drawCircleV(.{ .x = ball.pos.x - 2, .y = ball.pos.y - 2 }, ball.radius * 0.35, col.paddleHi);
        }
    }

    fn drawBoss(self: *const Renderer, g: *const Game) void {
        const b = &g.boss;
        const diving = b.chargeState == .diving;
        const bob: f32 = if (diving) 0 else @sin(self.time * 2.2) * 3;
        const x = b.rect.x;
        const y = b.rect.y + bob;
        const body = if (b.phase == 2) col.bossBody2 else col.bossBody;
        const jitter: f32 = if (b.phase == 2 and !diving) @sin(self.time * 30) * 1.5 else 0;
        // Ghost pass-through: the body turns translucent for the window.
        const alpha: f32 = if (b.ghosted) 0.45 else 1.0;
        // Telegraph: the boss flashes red-white so the dive reads as coming.
        const telegraphing = b.chargeState == .telegraph;
        const teleFlash = telegraphing and @sin(self.time * 30) > 0;

        // dive trail: a streak of light trailing the diving body, aligned
        // with its locked dive direction. The beam starts on the body's edge
        // along that direction, so a steep dive never pokes a stub out
        // under the boss's bottom line.
        if (diving) {
            const vlen = @max(1.0, @sqrt(b.diveVel.x * b.diveVel.x + b.diveVel.y * b.diveVel.y));
            const ux = -b.diveVel.x / vlen;
            const uy = -b.diveVel.y / vlen;
            const edge = @min(
                b.rect.h / 2 / @max(0.001, @abs(uy)),
                b.rect.w / 2 / @max(0.001, @abs(ux)),
            );
            drawBeam(
                x + b.rect.w / 2 + ux * edge,
                y + b.rect.h / 2 + uy * edge,
                ux,
                uy,
                gmod.ChargeTrailLen,
                b.rect.w - 40,
                col.projectile,
                0.35,
                0,
            );
        }

        // glow
        rl.drawRectangleRounded(.{ .x = x - 6 + jitter, .y = y - 6, .width = b.rect.w + 12, .height = b.rect.h + 12 }, 0.3, 8, body.fade(0.25 * alpha));
        // body
        const bodyCol = if (teleFlash) col.ballCore else body;
        rl.drawRectangleGradientV(fi(x + jitter), fi(y), fi(b.rect.w), fi(b.rect.h), bodyCol.brightness(0.3).fade(alpha), col.bossDark.fade(alpha));
        // armor plates
        for (0..4) |i| {
            rl.drawRectangle(fi(x + jitter) + 12 + @as(i32, @intCast(i)) * 38, fi(y) + 8, 26, 6, body.brightness(0.5).fade(alpha));
        }
        // horns
        rl.drawTriangle(
            .{ .x = x + 20 + jitter, .y = y },
            .{ .x = x + 34 + jitter, .y = y },
            .{ .x = x + 27 + jitter, .y = y - 16 },
            col.bossDark.fade(alpha),
        );
        rl.drawTriangle(
            .{ .x = x + b.rect.w - 34 + jitter, .y = y },
            .{ .x = x + b.rect.w - 20 + jitter, .y = y },
            .{ .x = x + b.rect.w - 27 + jitter, .y = y - 16 },
            col.bossDark.fade(alpha),
        );
        // eyes track the first ball
        const target = if (g.ballCount > 0) g.balls[0].pos else Vec2.init(400, 560);
        for (0..2) |i| {
            const ex = x + 48 + @as(f32, @floatFromInt(i)) * 64 + jitter;
            const ey = y + 28;
            rl.drawCircleV(.{ .x = ex, .y = ey }, 11, col.ballCore.fade(alpha));
            const dx = target.x - ex;
            const dy = target.y - ey;
            const len = @max(1, @sqrt(dx * dx + dy * dy));
            rl.drawCircleV(.{ .x = ex + dx / len * 4, .y = ey + dy / len * 4 }, 5, if (b.phase == 2) col.laser else col.bossDark);
        }
        // charge-up mouth glow before firing
        if (b.fireTimer < 0.5 and b.chargeState == .idle and !b.ghosted) {
            const pulse = 0.5 + 0.5 * @sin(self.time * 25);
            rl.drawCircleGradient(.{ .x = x + b.rect.w / 2 + jitter, .y = y + b.rect.h }, 14 + 6 * pulse, col.projectile.fade(0.8), col.projectile.fade(0));
        }
        // stunned: stars circling overhead, and the body slumps (drawn dim)
        if (b.chargeState == .stunned) {
            for (0..3) |i| {
                const ang = self.time * 4 + @as(f32, @floatFromInt(i)) * 2.094;
                const sx = x + b.rect.w / 2 + @cos(ang) * 30;
                const sy = y - 12 + @sin(ang) * 7;
                rl.drawCircleV(.{ .x = sx, .y = sy }, 4, col.gold);
            }
        }
        // hit flash
        if (b.flashTimer > 0) {
            rl.drawRectangleRounded(.{ .x = x, .y = y, .width = b.rect.w, .height = b.rect.h }, 0.2, 6, col.ballCore.fade(0.7));
        }
        // HP bar
        const frac = @as(f32, @floatFromInt(b.hp)) / @as(f32, @floatFromInt(@max(1, b.maxHp)));
        rl.drawRectangle(250, 36, 300, 10, col.bgTop.fade(0.8));
        rl.drawRectangle(250, 36, fi(300 * frac), 10, if (b.phase == 2) col.bossBody2 else col.paddleSticky);
        rl.drawRectangleLines(250, 36, 300, 10, col.hud.fade(0.6));
    }

    /// Splitter minis: a shrunk boss body with its own HP bar, ghost
    /// translucency, and charger telegraph/stun states.
    fn drawMinis(self: *const Renderer, g: *const Game) void {
        for (g.minis[0..g.miniCount]) |*m| {
            if (!m.alive) continue;
            const x = m.rect.x;
            const y = m.rect.y;
            const body = if (m.phase == 2) col.bossBody2 else col.bossBody;
            const alpha: f32 = if (m.ghosted) 0.45 else 1.0;
            const teleFlash = m.chargeState == .telegraph and @sin(self.time * 30) > 0;

            // glow + body
            rl.drawRectangleRounded(.{ .x = x - 4, .y = y - 4, .width = m.rect.w + 8, .height = m.rect.h + 8 }, 0.3, 8, body.fade(0.25 * alpha));
            const bodyCol = if (teleFlash) col.ballCore else body;
            rl.drawRectangleGradientV(fi(x), fi(y), fi(m.rect.w), fi(m.rect.h), bodyCol.brightness(0.3).fade(alpha), col.bossDark.fade(alpha));
            // eyes
            for (0..2) |i| {
                const ex = x + 24 + @as(f32, @floatFromInt(i)) * 32;
                rl.drawCircleV(.{ .x = ex, .y = y + m.rect.h / 2 }, 6, col.ballCore.fade(alpha));
                rl.drawCircleV(.{ .x = ex, .y = y + m.rect.h / 2 + 1 }, 3, if (m.phase == 2) col.laser else col.bossDark);
            }
            // stun stars
            if (m.chargeState == .stunned) {
                for (0..3) |i| {
                    const ang = self.time * 4 + @as(f32, @floatFromInt(i)) * 2.094;
                    const sx = x + m.rect.w / 2 + @cos(ang) * 20;
                    const sy = y - 8 + @sin(ang) * 5;
                    rl.drawCircleV(.{ .x = sx, .y = sy }, 3, col.gold);
                }
            }
            // hit flash
            if (m.flashTimer > 0) {
                rl.drawRectangleRounded(.{ .x = x, .y = y, .width = m.rect.w, .height = m.rect.h }, 0.2, 6, col.ballCore.fade(0.7));
            }
            // per-mini HP bar above the body
            const frac = @as(f32, @floatFromInt(m.hp)) / @as(f32, @floatFromInt(@max(1, m.maxHp)));
            rl.drawRectangle(fi(x), fi(y) - 8, fi(m.rect.w), 4, col.bgTop.fade(0.8));
            rl.drawRectangle(fi(x), fi(y) - 8, fi(m.rect.w * frac), 4, if (m.phase == 2) col.bossBody2 else col.paddleSticky);
        }
    }

    fn drawHud(self: *const Renderer, g: *const Game) void {
        var buf: [64]u8 = undefined;
        const score = fmtZ(&buf, "SCORE {d}", .{g.score});
        rl.drawText(score, 16, 10, 20, col.hud);
        const hi = fmtZ(&buf, "HI {d}", .{g.highScore});
        rl.drawText(hi, 340, 10, 20, col.gold);
        const lvl = fmtZ(&buf, "LV {d}", .{g.levelIndex + 1});
        rl.drawText(lvl, 700, 10, 20, col.hudDim);

        // lives as ball icons
        for (0..@intCast(@max(0, g.lives))) |i| {
            const lx = 26.0 + @as(f32, @floatFromInt(i)) * 24;
            rl.drawCircleGradient(.{ .x = lx, .y = 585 }, 10, col.ballGlow.fade(0.4), col.ballGlow.fade(0));
            rl.drawCircleV(.{ .x = lx, .y = 585 }, 6, col.ballCore);
        }

        // combo
        if (g.combo >= 2) {
            const flash = 0.6 + 0.4 * @sin(self.time * 12);
            const combo = fmtZ(&buf, "COMBO x{d}", .{g.combo});
            const w = rl.measureText(combo, 22);
            rl.drawText(combo, @divTrunc(800 - w, 2), 62, 22, col.gold.fade(flash));
        }

        // active power-up timers
        var y: f32 = 545;
        if (g.paddleSizeTimer > 0) {
            const tierCol = if (g.paddleTier == .enlarge) c(0x3ec6ff) else powerColor(.paddleShrink);
            const tierLetter: [:0]const u8 = if (g.paddleTier == .enlarge) "E" else "s";
            self.drawTimerBar(700, y, g.paddleSizeTimer / gmod.PaddleTierDuration, tierCol, tierLetter);
            y -= 18;
        }
        if (g.slowTimer > 0) {
            self.drawTimerBar(700, y, g.slowTimer / gmod.EffectDuration, c(0x5a7fff), "S");
            y -= 18;
        }
        if (g.laserTimer > 0) {
            self.drawTimerBar(700, y, g.laserTimer / gmod.EffectDuration, col.paddleLaser, "L");
            y -= 18;
        }
        if (g.stickyTimer > 0) {
            self.drawTimerBar(700, y, g.stickyTimer / gmod.StickyDuration, col.paddleSticky, "B");
            y -= 18;
        }
        if (g.invertedTimer > 0) {
            self.drawTimerBar(700, y, g.invertedTimer / gmod.EffectDuration, powerColor(.inverted), "I");
            y -= 18;
        }
        if (g.overdriveTimer > 0) {
            self.drawTimerBar(700, y, g.overdriveTimer / gmod.EffectDuration, powerColor(.overdrive), "O");
            y -= 18;
        }
        if (g.chaosTimer > 0) {
            self.drawTimerBar(700, y, g.chaosTimer / gmod.EffectDuration, powerColor(.chaos), "C");
            y -= 18;
        }
        if (g.fireballTimer > 0) {
            self.drawTimerBar(700, y, g.fireballTimer / gmod.FireballDuration, powerColor(.fireball), "F");
            y -= 18;
        }
    }

    fn drawTimerBar(self: *const Renderer, x: f32, y: f32, frac: f32, color: rl.Color, letter: [:0]const u8) void {
        _ = self;
        rl.drawRectangleV(.{ .x = x, .y = y }, .{ .x = 60, .y = 8 }, color.fade(0.25));
        rl.drawRectangleV(.{ .x = x, .y = y }, .{ .x = 60 * @max(0, @min(1, frac)), .y = 8 }, color);
        rl.drawText(letter, fi(x + 66), fi(y - 3), 14, color);
    }

    fn drawTitle(self: *const Renderer, g: *const Game) void {
        const t = self.time;
        // logo with drop shadow
        const title = "BRICKADE";
        const tw = rl.measureText(title, 64);
        const lx = @divTrunc(800 - tw, 2);
        rl.drawText(title, lx + 4, 144, 64, col.bossDark);
        rl.drawText(title, lx, 140, 64, col.gold);
        rl.drawText(title, lx, 140, 64, col.ballCore.fade(0.15 + 0.1 * @sin(t * 3)));
        // Touch devices get a purpose-built layout: tappable difficulty tiles,
        // a wide GAME START button and a STAGE SELECT button (no row cursor).
        if (self.touchActive) {
            self.drawTitleTouch(g);
            return;
        }
        // difficulty selector: three slots centered on the screen center, so
        // the widest option (NORMAL) sits exactly centered when selected.
        const names = [3][:0]const u8{ "EASY", "NORMAL", "HARD" };
        const diffLabel = "DIFFICULTY";
        const diffActive = g.menuRow == 0;
        rl.drawText(diffLabel, @divTrunc(800 - rl.measureText(diffLabel, 20), 2), 252, 20, if (diffActive) col.hud else col.hudDim);
        for (names, 0..) |name, i| {
            const cx: i32 = 400 + (@as(i32, @intCast(i)) - 1) * 160; // slot centers 240/400/560
            self.drawSelectorOption(cx, 284, name, i == @backingInt(g.difficulty), diffActive);
        }

        // GAME START row: begins the run at the selected stage.
        const startActive = g.menuRow == 1;
        self.drawSelectorOption(400, 348, "GAME START", true, startActive);
        // STAGE SELECT row: opens the dedicated stage-select screen (grid +
        // medal pips), replacing the old cramped inline stage selector.
        self.drawSelectorOption(400, 404, "STAGE SELECT", true, g.menuRow == 2);

        if (@sin(t * 4) > -0.2) {
            var pbuf: [48]u8 = undefined;
            const press = self.prompt(&pbuf, if (g.menuRow == 2) "TO OPEN" else "TO START");
            rl.drawText(press, @divTrunc(800 - rl.measureText(press, 22), 2), 460, 22, col.ballCore);
        }

        const hi = "HI-SCORE";
        rl.drawText(hi, @divTrunc(800 - rl.measureText(hi, 18), 2), 500, 18, col.hudDim);
        var buf: [32]u8 = undefined;
        const his = fmtZ(&buf, "{d}", .{g.highScore});
        rl.drawText(his, @divTrunc(800 - rl.measureText(his, 24), 2), 522, 24, col.gold);
    }

    /// Touch title layout: labels above the tappable difficulty tiles, a
    /// GAME START button and a STAGE SELECT button side by side, with the
    /// hi-score kept small at the bottom.
    fn drawTitleTouch(self: *const Renderer, g: *const Game) void {
        const diffNames = [3][:0]const u8{ "EASY", "NORMAL", "HARD" };

        const dl = "DIFFICULTY";
        rl.drawText(dl, @divTrunc(800 - rl.measureText(dl, 20), 2), 236, 20, col.hud);
        for (touchui.difficultyTiles, diffNames, 0..) |r, name, i| {
            self.drawTouchTile(toRl(r), name, 22, i == @backingInt(g.difficulty));
        }

        self.drawTouchButton(toRl(touchui.startButton), "GAME START", col.paddle);
        self.drawTouchButton(toRl(touchui.stageMenuButton), "STAGE SELECT", col.gold);

        var buf: [32]u8 = undefined;
        const hi = fmtZ(&buf, "HI-SCORE {d}", .{g.highScore});
        rl.drawText(hi, @divTrunc(800 - rl.measureText(hi, 16), 2), 546, 16, col.hudDim);
    }

    /// Stage-select screen: an 8-column grid of stage tiles with medal pips
    /// for the currently selected difficulty (switching difficulty on the
    /// title swaps the set). Keyboard/gamepad move a cursor and confirm; on
    /// touch every tile is a direct tap-to-start target plus a BACK button.
    fn drawStageSelect(self: *const Renderer, g: *const Game) void {
        const medals = g.difficultyMedals();
        const diffNames = [3][:0]const u8{ "EASY", "NORMAL", "HARD" };

        // heading
        const head = "SELECT STAGE";
        const hw = rl.measureText(head, 40);
        rl.drawText(head, @divTrunc(800 - hw, 2) + 3, 103, 40, col.bossDark);
        rl.drawText(head, @divTrunc(800 - hw, 2), 100, 40, col.gold);
        // whose medals these are
        var dbuf: [32]u8 = undefined;
        const dl = fmtZ(&dbuf, "MEDALS: {s}", .{diffNames[@backingInt(g.difficulty)]});
        rl.drawText(dl, @divTrunc(800 - rl.measureText(dl, 18), 2), 168, 18, col.hudDim);

        // grid tiles: stage number + medal pips
        for (touchui.stageSelectTiles, 0..) |r, i| {
            const cursor = !self.touchActive and i == g.stageCursor;
            const rr = toRl(r);
            rl.drawRectangleRounded(rr, 0.18, 10, if (cursor) col.gold.fade(0.22) else col.hudDim.fade(0.16));
            if (cursor) rl.drawRectangleRoundedLines(rr, 0.18, 10, col.gold.fade(0.9));
            var nbuf: [8]u8 = undefined;
            const num = fmtZ(&nbuf, "{d}", .{i + 1});
            const numW: f32 = @floatFromInt(rl.measureText(num, 28));
            rl.drawText(num, fi(rr.x + (rr.width - numW) / 2), fi(rr.y + 16), 28, if (cursor) col.gold else col.hud);
            // pips: speedrun + flawless on every tile, champion on the last
            const last = i == levels.LEVEL_COUNT - 1;
            var pipX = rr.x + rr.width / 2 - (if (last) @as(f32, 24) else @as(f32, 12));
            const pipY = rr.y + rr.height - 14;
            self.drawMedalPip(pipX, pipY, medals.speedrun[i], col.gold);
            pipX += 24;
            self.drawMedalPip(pipX, pipY, medals.flawless[i], col.paddle);
            if (last) {
                pipX += 24;
                self.drawMedalPip(pipX, pipY, medals.champion, col.bumper);
            }
        }

        // pip legend
        const legendY: f32 = 448;
        self.drawLegendItem(220, legendY, "SPEEDRUN", col.gold);
        self.drawLegendItem(400, legendY, "FLAWLESS", col.paddle);
        self.drawLegendItem(580, legendY, "CHAMPION", col.bumper);

        if (self.touchActive) {
            self.drawTouchButton(toRl(touchui.stageSelectBack), "BACK", col.laser);
        } else if (@sin(self.time * 4) > -0.2) {
            const back = "PRESS ESC TO GO BACK";
            rl.drawText(back, @divTrunc(800 - rl.measureText(back, 18), 2), 510, 18, col.hudDim);
        }
    }

    /// One medal pip: a filled dot when earned, a faint ring when not (so
    /// every medal shows as collectible).
    fn drawMedalPip(self: *const Renderer, cx: f32, cy: f32, earned: bool, color: rl.Color) void {
        _ = self;
        if (earned) {
            rl.drawCircle(fi(cx), fi(cy), 5, color);
        } else {
            rl.drawCircleLines(fi(cx), fi(cy), 5, color.fade(0.3));
        }
    }

    /// Legend entry: colored dot + label, centered on `cx`.
    fn drawLegendItem(self: *const Renderer, cx: f32, y: f32, label: [:0]const u8, color: rl.Color) void {
        _ = self;
        const lw: f32 = @floatFromInt(rl.measureText(label, 14));
        const total = 14 + lw;
        const x0 = cx - total / 2;
        rl.drawCircle(@intFromFloat(x0 + 5), @as(i32, @intFromFloat(y)) + 7, 5, color);
        rl.drawText(label, @intFromFloat(x0 + 18), @intFromFloat(y), 14, col.hudDim);
    }

    /// One tappable title tile: dim rounded tile, gold highlight when selected.
    fn drawTouchTile(self: *const Renderer, r: rl.Rectangle, label: [:0]const u8, fontSize: i32, selected: bool) void {
        _ = self;
        rl.drawRectangleRounded(r, 0.2, 10, if (selected) col.gold.fade(0.22) else col.hudDim.fade(0.16));
        if (selected) rl.drawRectangleRoundedLines(r, 0.2, 10, col.gold.fade(0.9));
        const tw: f32 = @floatFromInt(rl.measureText(label, fontSize));
        const tx = r.x + (r.width - tw) / 2;
        const ty = r.y + (r.height - @as(f32, @floatFromInt(fontSize))) / 2;
        rl.drawText(label, fi(tx), fi(ty), fontSize, if (selected) col.gold else col.hud);
    }

    /// One big tappable button (START / CONTINUE / QUIT): accent-tinted tile
    /// with a border and a centered label.
    fn drawTouchButton(self: *const Renderer, r: rl.Rectangle, label: [:0]const u8, accent: rl.Color) void {
        _ = self;
        rl.drawRectangleRounded(r, 0.18, 12, accent.fade(0.2));
        rl.drawRectangleRoundedLines(r, 0.18, 12, accent.fade(0.85));
        const fontSize: i32 = 28;
        const tw: f32 = @floatFromInt(rl.measureText(label, fontSize));
        const tx = r.x + (r.width - tw) / 2;
        const ty = r.y + (r.height - @as(f32, @floatFromInt(fontSize))) / 2;
        rl.drawText(label, fi(tx), fi(ty), fontSize, col.ballCore);
    }

    /// One selector slot. On the active row the selected option gets flashing
    /// "< NAME >" arrows (the whole unit centered on `cx` so both gaps match)
    /// and the others render dimmed; on the inactive row no arrows are drawn,
    /// the current value shows plain and the rest stay faint.
    fn drawSelectorOption(self: *const Renderer, cx: i32, y: i32, name: [:0]const u8, selected: bool, rowActive: bool) void {
        const t = self.time;
        if (!rowActive) {
            const nw = rl.measureText(name, 18);
            // the current pick stays clearly visible (white) while this row
            // is inactive, so the player knows what is selected so far.
            const optCol = if (selected) col.ballCore else col.hudDim.fade(0.6);
            rl.drawText(name, cx - @divTrunc(nw, 2), y + 2, 18, optCol);
            return;
        }
        if (selected) {
            const nw = rl.measureText(name, 24);
            const wlt = rl.measureText("<", 24);
            const wgt = rl.measureText(">", 24);
            const gap: i32 = 10;
            const groupW = wlt + gap + nw + gap + wgt;
            const sx = cx - @divTrunc(groupW, 2);
            const flash = 0.7 + 0.3 * @sin(t * 6);
            const aCol = col.gold.fade(flash);
            rl.drawText("<", sx, y, 24, aCol);
            rl.drawText(">", sx + wlt + gap + nw + gap, y, 24, aCol);
            rl.drawText(name, sx + wlt + gap, y, 24, col.gold);
        } else {
            const nw = rl.measureText(name, 18);
            rl.drawText(name, cx - @divTrunc(nw, 2), y + 2, 18, col.hudDim.fade(0.6));
        }
    }

    fn drawOverlays(self: *const Renderer, g: *const Game) void {
        var buf: [96]u8 = undefined;
        var pbuf: [40]u8 = undefined;
        switch (g.phase) {
            .paused => {
                rl.drawRectangle(0, 0, 800, 600, col.bgTop.fade(0.6));
                const p = "PAUSED";
                rl.drawText(p, @divTrunc(800 - rl.measureText(p, 48), 2), 220, 48, col.ballCore);
                if (self.touchActive) {
                    // Touch: two big buttons, one tap each.
                    self.drawTouchButton(toRl(touchui.continueButton), "CONTINUE", col.paddle);
                    self.drawTouchButton(toRl(touchui.quitButton), "QUIT", col.laser);
                    return;
                }
                // same selector language as the title menu: flashing arrows on
                // the highlighted option, dimmed text on the other.
                const names = [2][:0]const u8{ "CONTINUE", "QUIT" };
                for (names, 0..) |name, i| {
                    const y: i32 = 310 + @as(i32, @intCast(i)) * 44;
                    self.drawSelectorOption(400, y, name, i == @as(usize, g.pauseMenuIndex), true);
                }
            },
            .levelClear => {
                rl.drawRectangle(0, 0, 800, 600, col.bgTop.fade(0.65));
                const p = "LEVEL CLEAR!";
                rl.drawText(p, @divTrunc(800 - rl.measureText(p, 44), 2), 200, 44, col.gold);
                const sc = fmtZ(&buf, "TIME BONUS  {d}", .{g.lastTimeBonus});
                rl.drawText(sc, @divTrunc(800 - rl.measureText(sc, 22), 2), 280, 22, col.paddle);
                const next = self.prompt(&pbuf, "FOR NEXT LEVEL");
                rl.drawText(next, @divTrunc(800 - rl.measureText(next, 18), 2), 340, 18, col.ballCore.fade(0.6 + 0.4 * @sin(self.time * 5)));
            },
            .gameOver => {
                rl.drawRectangle(0, 0, 800, 600, col.bgTop.fade(0.7));
                const p = "GAME OVER";
                rl.drawText(p, @divTrunc(800 - rl.measureText(p, 52), 2), 220, 52, col.laser);
                const sc = fmtZ(&buf, "SCORE  {d}", .{g.score});
                rl.drawText(sc, @divTrunc(800 - rl.measureText(sc, 24), 2), 300, 24, col.hud);
                const again = self.prompt(&pbuf, "FOR TITLE");
                rl.drawText(again, @divTrunc(800 - rl.measureText(again, 18), 2), 350, 18, col.hudDim);
            },
            .victory => {
                rl.drawRectangle(0, 0, 800, 600, col.bgTop.fade(0.55));
                const p = "YOU WIN!";
                const flash = 0.75 + 0.25 * @sin(self.time * 8);
                rl.drawText(p, @divTrunc(800 - rl.measureText(p, 56), 2) + 3, 203, 56, col.bossDark);
                rl.drawText(p, @divTrunc(800 - rl.measureText(p, 56), 2), 200, 56, col.gold.fade(flash));
                const sc = fmtZ(&buf, "FINAL SCORE  {d}", .{g.score});
                rl.drawText(sc, @divTrunc(800 - rl.measureText(sc, 26), 2), 290, 26, col.ballCore);
                const again = self.prompt(&pbuf, "FOR TITLE");
                rl.drawText(again, @divTrunc(800 - rl.measureText(again, 18), 2), 340, 18, col.hudDim);
            },
            else => {},
        }
    }
};

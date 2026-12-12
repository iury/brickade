//! Touch UI: the layout of the on-screen controls and the per-touchpoint
//! hit resolution that turns raw touches into game input. Pure (no raylib),
//! so it is fully unit-testable — see SPEC.md.
//!
//! The layout lives in world coordinates (the same 800x600 space the game
//! renders in). `resolve()` maps a world point to the control under it for a
//! given screen. `Tracker` turns a stream of per-frame touch samples into the
//! movement / action / pick decisions the game consumes. Touch points are
//! tracked by their stable platform id (raylib `getTouchPointId`), so finger
//! tracking is immune to raylib's index compaction when a finger lifts.

const std = @import("std");
const physics = @import("physics.zig");
const levels = @import("levels.zig");

pub const Vec2 = physics.Vec2;
pub const Rect = physics.Rect;

// ---------------------------------------------------------------- layout
// All rectangles are in world coordinates (800x600). render.zig draws the
// tiles from these same rects, so hit areas and pixels never drift apart.

/// On-screen pause button (top-right). Drawn while playing or paused.
pub const pauseButton = Rect.init(748, 44, 40, 40);

/// On-screen fullscreen button (top-right, left of pause). Drawn on
/// non-playing screens in wasm builds only.
pub const fullscreenButton = Rect.init(700, 44, 40, 40);

/// Movement overlay: hold-to-steer tiles in the bottom corners (playing only).
pub const moveLeft = Rect.init(24, 504, 72, 72);
pub const moveRight = Rect.init(704, 504, 72, 72);

/// Title screen (touch): three difficulty tiles, direct selection.
pub const difficultyTiles = [3]Rect{
    Rect.init(155, 268, 150, 56),
    Rect.init(325, 268, 150, 56),
    Rect.init(495, 268, 150, 56),
};

/// Title screen (touch): the wide GAME START button — begins a run at the
/// selected stage.
pub const startButton = Rect.init(155, 390, 230, 64);

/// Title screen (touch): the STAGE tile opens the stage-select screen.
pub const stageMenuButton = Rect.init(415, 390, 230, 64);

/// Stage-select screen (touch + keyboard): one 80×80 tile per level in an
/// 8-column grid (mobile-friendly targets), medal pips drawn inside by
/// render.zig. Sized from the level count, so M7's 16 levels fill 8×2.
pub const stageSelectTiles: [levels.LEVEL_COUNT]Rect = blk: {
    var rects: [levels.LEVEL_COUNT]Rect = undefined;
    var i: usize = 0;
    while (i < levels.LEVEL_COUNT) : (i += 1) {
        const col = i % 8;
        const row = i / 8;
        rects[i] = Rect.init(
            38 + @as(f32, @floatFromInt(col)) * 92,
            230 + @as(f32, @floatFromInt(row)) * 100,
            80,
            80,
        );
    }
    break :blk rects;
};

/// Stage-select screen (touch): the BACK button returns to the title.
pub const stageSelectBack = Rect.init(250, 490, 300, 60);

/// Pause menu (touch): big CONTINUE / QUIT buttons, one tap each.
pub const continueButton = Rect.init(250, 300, 300, 70);
pub const quitButton = Rect.init(250, 390, 300, 70);

// ---------------------------------------------------------------- screens

/// Which screen layout a world point is resolved against. main.zig maps the
/// game phase onto this.
pub const Screen = enum { title, stageSelect, playing, paused, results };

/// A control under a touch point.
pub const Target = enum {
    moveLeft, // hold: steer left
    moveRight, // hold: steer right
    pause, // tap: toggle pause (the on-screen pause button)
    fullscreen, // tap: toggle fullscreen
    difficulty, // tap: pick difficulty tile `index` (title)
    stageMenu, // tap: STAGE tile — open the stage-select screen (title)
    stage, // tap: stage grid tile `index` — start there (stage select)
    stageBack, // tap: BACK — return to the title (stage select)
    start, // tap: START (title) — begin a run at the selected stage
    pauseContinue, // tap: CONTINUE (pause menu)
    pauseQuit, // tap: QUIT (pause menu)
    tap, // free tap: launch (playing) / confirm (results)
};

/// The resolved control plus the tile index for difficulty/stage picks.
pub const Hit = struct {
    target: Target,
    index: u8 = 0,
};

/// Resolve a world point to the control under it, or null when the point is
/// on dead space. Dead space on the title and pause screens does nothing;
/// dead space while playing / on results screens is a free tap.
pub fn resolve(pos: Vec2, screen: Screen) ?Hit {
    return switch (screen) {
        .title => resolveTitle(pos),
        .stageSelect => resolveStageSelect(pos),
        .playing => resolvePlaying(pos),
        .paused => resolvePaused(pos),
        .results => resolveResults(pos),
    };
}

fn resolvePlaying(pos: Vec2) ?Hit {
    if (moveLeft.contains(pos)) return .{ .target = .moveLeft };
    if (moveRight.contains(pos)) return .{ .target = .moveRight };
    if (pauseButton.contains(pos)) return .{ .target = .pause };
    return .{ .target = .tap }; // anywhere else: launch
}

fn resolvePaused(pos: Vec2) ?Hit {
    if (continueButton.contains(pos)) return .{ .target = .pauseContinue };
    if (quitButton.contains(pos)) return .{ .target = .pauseQuit };
    if (pauseButton.contains(pos)) return .{ .target = .pause };
    if (fullscreenButton.contains(pos)) return .{ .target = .fullscreen };
    return null; // dead space: the pause menu is button-driven
}

fn resolveTitle(pos: Vec2) ?Hit {
    for (difficultyTiles, 0..) |r, i| {
        if (r.contains(pos)) return .{ .target = .difficulty, .index = @intCast(i) };
    }
    if (stageMenuButton.contains(pos)) return .{ .target = .stageMenu };
    if (startButton.contains(pos)) return .{ .target = .start };
    if (fullscreenButton.contains(pos)) return .{ .target = .fullscreen };
    return null; // dead space: only START starts
}

fn resolveStageSelect(pos: Vec2) ?Hit {
    for (stageSelectTiles, 0..) |r, i| {
        if (r.contains(pos)) return .{ .target = .stage, .index = @intCast(i) };
    }
    if (stageSelectBack.contains(pos)) return .{ .target = .stageBack };
    if (fullscreenButton.contains(pos)) return .{ .target = .fullscreen };
    return null; // dead space: the grid and BACK are button-driven
}

fn resolveResults(pos: Vec2) ?Hit {
    if (fullscreenButton.contains(pos)) return .{ .target = .fullscreen };
    return .{ .target = .tap }; // tap anywhere to confirm
}

// ---------------------------------------------------------------- tracker

/// One observed touch point for the current frame.
pub const TouchSample = struct {
    id: i32, // stable platform touch id (raylib getTouchPointId)
    world: Vec2, // position in world coordinates
};

/// The per-frame decisions derived from the touch stream. main.zig folds
/// these into the game Input.
pub const FrameInput = struct {
    moveDir: f32 = 0, // -1/0/+1 from held movement tiles (both held = 0)
    moveLeftHeld: bool = false, // for rendering: brighten the pressed tile
    moveRightHeld: bool = false,
    action: bool = false, // a free tap released this frame (launch / confirm)
    pause: bool = false, // the pause button was tapped this frame
    fullscreen: bool = false, // the fullscreen button was tapped this frame
    selectDifficulty: ?u8 = null, // a difficulty tile was tapped (title)
    openStageMenu: bool = false, // the STAGE tile was tapped (title)
    selectStage: ?u8 = null, // a stage grid tile was tapped (stage select)
    stageBack: bool = false, // BACK was tapped (stage select)
    startPressed: bool = false, // START was tapped (title)
    pickPause: ?u8 = null, // 0 = CONTINUE, 1 = QUIT (pause menu)
};

const maxTracked = 16; // headroom over raylib's MAX_TOUCH_POINTS (8)
const tapMaxTime: f64 = 0.35; // a tap is a quick release...
const tapMaxTravel: f32 = 50; // ...with almost no travel (world px).

const Tracked = struct {
    active: bool = false,
    id: i32 = 0,
    startTime: f64 = 0,
    startPos: Vec2 = .{},
    lastPos: Vec2 = .{},
    consumed: bool = false, // touched an interactive control at some point
    tapEligible: bool = false, // was on free-tap space at some point
};

/// Tracks touch points across frames by their stable id and turns them into
/// FrameInput. Hit-testing is stateless per frame (every sample is re-resolved
/// from scratch), so it is immune to raylib's touch-index compaction.
pub const Tracker = struct {
    slots: [maxTracked]Tracked = @splat(.{}),

    pub fn update(self: *Tracker, samples: []const TouchSample, screen: Screen, now: f64) FrameInput {
        var out = FrameInput{};

        // Match each sample to a slot (claiming one for a new finger), resolve
        // it, and accumulate movement / fire press buttons.
        for (samples) |s| {
            const slot = self.slotFor(s.id);
            const fresh = !slot.active;
            if (fresh) {
                slot.* = .{
                    .active = true,
                    .id = s.id,
                    .startTime = now,
                    .startPos = s.world,
                    .lastPos = s.world,
                };
            } else {
                slot.lastPos = s.world;
            }
            const hit = resolve(s.world, screen) orelse continue;
            switch (hit.target) {
                .moveLeft => {
                    out.moveDir -= 1;
                    out.moveLeftHeld = true;
                    slot.consumed = true;
                },
                .moveRight => {
                    out.moveDir += 1;
                    out.moveRightHeld = true;
                    slot.consumed = true;
                },
                .tap => slot.tapEligible = true,
                else => slot.consumed = true,
            }
            // Press buttons fire once, on the frame the finger lands.
            if (fresh) switch (hit.target) {
                .pause => out.pause = true,
                .fullscreen => out.fullscreen = true,
                .difficulty => out.selectDifficulty = hit.index,
                .stageMenu => out.openStageMenu = true,
                .stage => out.selectStage = hit.index,
                .stageBack => out.stageBack = true,
                .start => out.startPressed = true,
                .pauseContinue => out.pickPause = 0,
                .pauseQuit => out.pickPause = 1,
                else => {},
            };
        }

        // Fingers that lifted this frame: a quick, near-stationary release on
        // free-tap space is the contextual action (launch / confirm).
        for (&self.slots) |*slot| {
            if (!slot.active) continue;
            var stillDown = false;
            for (samples) |s| {
                if (s.id == slot.id) {
                    stillDown = true;
                    break;
                }
            }
            if (stillDown) continue;
            slot.active = false;
            if (slot.tapEligible and !slot.consumed and (now - slot.startTime) < tapMaxTime) {
                const dx = slot.lastPos.x - slot.startPos.x;
                const dy = slot.lastPos.y - slot.startPos.y;
                if (dx * dx + dy * dy < tapMaxTravel * tapMaxTravel) out.action = true;
            }
        }

        out.moveDir = std.math.clamp(out.moveDir, -1, 1);
        return out;
    }

    /// The slot for touch id `id`, claiming a free slot for a new finger.
    fn slotFor(self: *Tracker, id: i32) *Tracked {
        for (&self.slots) |*slot| {
            if (slot.active and slot.id == id) return slot;
        }
        for (&self.slots) |*slot| {
            if (!slot.active) return slot;
        }
        return &self.slots[0]; // more fingers than slots: recycle slot 0
    }
};

// ---------------------------------------------------------------- tests

const testing = std.testing;

fn sample(id: i32, x: f32, y: f32) TouchSample {
    return .{ .id = id, .world = .init(x, y) };
}

fn center(r: Rect) Vec2 {
    return .init(r.x + r.w / 2, r.y + r.h / 2);
}

test "resolve: playing movement tiles and pause button" {
    try testing.expectEqual(Target.moveLeft, (resolve(center(moveLeft), .playing).?.target));
    try testing.expectEqual(Target.moveRight, (resolve(center(moveRight), .playing).?.target));
    try testing.expectEqual(Target.pause, (resolve(center(pauseButton), .playing).?.target));
    // Free space is a launch tap.
    try testing.expectEqual(Target.tap, (resolve(.init(400, 300), .playing).?.target));
    // The fullscreen button is not drawn during play: that corner is free tap.
    try testing.expectEqual(Target.tap, (resolve(center(fullscreenButton), .playing).?.target));
}

test "resolve: title tiles pick by index, dead space does nothing" {
    const d1 = resolve(center(difficultyTiles[1]), .title).?;
    try testing.expectEqual(Target.difficulty, d1.target);
    try testing.expectEqual(@as(u8, 1), d1.index);
    try testing.expectEqual(Target.stageMenu, (resolve(center(stageMenuButton), .title).?.target));
    try testing.expectEqual(Target.start, (resolve(center(startButton), .title).?.target));
    try testing.expectEqual(Target.fullscreen, (resolve(center(fullscreenButton), .title).?.target));
    // Dead space: no tap-to-start on the title.
    try testing.expect(resolve(.init(400, 230), .title) == null);
}

test "resolve: stage select grid picks by index, BACK returns" {
    try testing.expectEqual(levels.LEVEL_COUNT, stageSelectTiles.len);
    const s4 = resolve(center(stageSelectTiles[4]), .stageSelect).?;
    try testing.expectEqual(Target.stage, s4.target);
    try testing.expectEqual(@as(u8, 4), s4.index);
    const sLast = resolve(center(stageSelectTiles[levels.LEVEL_COUNT - 1]), .stageSelect).?;
    try testing.expectEqual(Target.stage, sLast.target);
    try testing.expectEqual(@as(u8, @intCast(levels.LEVEL_COUNT - 1)), sLast.index);
    try testing.expectEqual(Target.stageBack, (resolve(center(stageSelectBack), .stageSelect).?.target));
    try testing.expectEqual(Target.fullscreen, (resolve(center(fullscreenButton), .stageSelect).?.target));
    // Dead space does nothing.
    try testing.expect(resolve(.init(400, 150), .stageSelect) == null);
    try testing.expect(resolve(.init(10, 10), .stageSelect) == null);
}

test "stage select tiles are mobile-friendly and inside the world" {
    for (stageSelectTiles) |r| {
        try testing.expect(r.w >= 64 and r.h >= 64); // thumb-sized targets
        try testing.expect(r.x >= 0 and r.y >= 0);
        try testing.expect(r.x + r.w <= 800 and r.y + r.h <= 600);
    }
    // No two tiles overlap.
    for (stageSelectTiles, 0..) |a, i| {
        for (stageSelectTiles[i + 1 ..]) |b| {
            const separated = a.x + a.w <= b.x or b.x + b.w <= a.x or
                a.y + a.h <= b.y or b.y + b.h <= a.y;
            try testing.expect(separated);
        }
    }
}

test "resolve: pause menu buttons, dead space does nothing" {
    try testing.expectEqual(Target.pauseContinue, (resolve(center(continueButton), .paused).?.target));
    try testing.expectEqual(Target.pauseQuit, (resolve(center(quitButton), .paused).?.target));
    try testing.expectEqual(Target.pause, (resolve(center(pauseButton), .paused).?.target));
    try testing.expectEqual(Target.fullscreen, (resolve(center(fullscreenButton), .paused).?.target));
    try testing.expect(resolve(.init(400, 500), .paused) == null);
}

test "resolve: results screens tap anywhere to confirm" {
    try testing.expectEqual(Target.tap, (resolve(.init(400, 300), .results).?.target));
    try testing.expectEqual(Target.fullscreen, (resolve(center(fullscreenButton), .results).?.target));
}

test "tracker: holding a movement tile steers, slide-off releases" {
    var t = Tracker{};
    const lp = center(moveLeft);
    var f = t.update(&.{sample(1, lp.x, lp.y)}, .playing, 0);
    try testing.expectEqual(@as(f32, -1), f.moveDir);
    try testing.expect(f.moveLeftHeld);
    // Still held: keeps steering.
    f = t.update(&.{sample(1, lp.x, lp.y)}, .playing, 0.1);
    try testing.expectEqual(@as(f32, -1), f.moveDir);
    // Slide off the tile: steering stops.
    f = t.update(&.{sample(1, 400, 300)}, .playing, 0.2);
    try testing.expectEqual(@as(f32, 0), f.moveDir);
    try testing.expect(!f.moveLeftHeld);
}

test "tracker: both movement tiles cancel out but both light up" {
    var t = Tracker{};
    const lp = center(moveLeft);
    const rp = center(moveRight);
    const f = t.update(&.{ sample(1, lp.x, lp.y), sample(2, rp.x, rp.y) }, .playing, 0);
    try testing.expectEqual(@as(f32, 0), f.moveDir);
    try testing.expect(f.moveLeftHeld);
    try testing.expect(f.moveRightHeld);
}

test "tracker: quick free tap fires the action" {
    var t = Tracker{};
    _ = t.update(&.{sample(1, 400, 300)}, .playing, 0);
    const f = t.update(&.{}, .playing, 0.1); // released quickly, no travel
    try testing.expect(f.action);
}

test "tracker: slow press and long drag do not tap" {
    var t = Tracker{};
    _ = t.update(&.{sample(1, 400, 300)}, .playing, 0);
    var f = t.update(&.{}, .playing, 1.0); // held a second
    try testing.expect(!f.action);

    t = Tracker{};
    _ = t.update(&.{sample(1, 400, 300)}, .playing, 0);
    _ = t.update(&.{sample(1, 500, 300)}, .playing, 0.1); // dragged 100 px
    f = t.update(&.{}, .playing, 0.2);
    try testing.expect(!f.action);
}

test "tracker: a movement-tile tap does not also launch" {
    var t = Tracker{};
    const lp = center(moveLeft);
    _ = t.update(&.{sample(1, lp.x, lp.y)}, .playing, 0);
    const f = t.update(&.{}, .playing, 0.1); // quick release on the tile
    try testing.expect(!f.action); // consumed by the movement tile
}

test "tracker: press buttons fire once on landing, not while held" {
    var t = Tracker{};
    const pp = center(pauseButton);
    var f = t.update(&.{sample(1, pp.x, pp.y)}, .playing, 0);
    try testing.expect(f.pause);
    f = t.update(&.{sample(1, pp.x, pp.y)}, .playing, 0.1); // still held
    try testing.expect(!f.pause);
    f = t.update(&.{}, .playing, 0.2); // released
    try testing.expect(!f.pause);
    // A fresh press fires again.
    f = t.update(&.{sample(1, pp.x, pp.y)}, .playing, 0.3);
    try testing.expect(f.pause);
}

test "tracker: title and stage-select picks carry their indices" {
    var t = Tracker{};
    const mp = center(stageMenuButton);
    var f = t.update(&.{sample(1, mp.x, mp.y)}, .title, 0);
    try testing.expect(f.openStageMenu);
    _ = t.update(&.{}, .title, 0.1); // observe the release
    const tp = center(stageSelectTiles[2]);
    f = t.update(&.{sample(1, tp.x, tp.y)}, .stageSelect, 0.2);
    try testing.expectEqual(@as(?u8, 2), f.selectStage);
    _ = t.update(&.{}, .stageSelect, 0.3);
    const bp = center(stageSelectBack);
    f = t.update(&.{sample(1, bp.x, bp.y)}, .stageSelect, 0.4);
    try testing.expect(f.stageBack);
}

test "tracker: dead-space taps on title and pause do nothing" {
    var t = Tracker{};
    _ = t.update(&.{sample(1, 400, 230)}, .title, 0);
    var f = t.update(&.{}, .title, 0.1);
    try testing.expect(!f.action);

    t = Tracker{};
    _ = t.update(&.{sample(1, 400, 500)}, .paused, 0);
    f = t.update(&.{}, .paused, 0.1);
    try testing.expect(!f.action);
}

test "tracker: results free tap confirms" {
    var t = Tracker{};
    _ = t.update(&.{sample(1, 400, 300)}, .results, 0);
    const f = t.update(&.{}, .results, 0.1);
    try testing.expect(f.action);
}

test "tracker: two thumbs can steer and tap at the same time" {
    var t = Tracker{};
    const lp = center(moveLeft);
    // Thumb A holds the left tile; thumb B taps free space.
    var f = t.update(&.{ sample(1, lp.x, lp.y), sample(2, 400, 300) }, .playing, 0);
    try testing.expectEqual(@as(f32, -1), f.moveDir);
    try testing.expect(!f.action); // thumb B still down, not released yet
    // Thumb A keeps steering; thumb B lifts -> the launch fires.
    f = t.update(&.{sample(1, lp.x, lp.y)}, .playing, 0.1);
    try testing.expectEqual(@as(f32, -1), f.moveDir);
    try testing.expect(f.action);
}

test "tracker: a reused touch id fires again once the release is observed" {
    // Browsers may reuse a Touch.identifier across taps. The slot is only
    // freed when an empty frame (no samples) is seen, so main.zig must feed
    // the tracker every frame — otherwise the next tap looks like the same
    // finger still held and never registers.
    var t = Tracker{};
    const s0 = center(stageSelectTiles[0]);
    const s1 = center(stageSelectTiles[1]);
    var f = t.update(&.{sample(7, s0.x, s0.y)}, .stageSelect, 0);
    try testing.expectEqual(@as(?u8, 0), f.selectStage);
    // Without the release the reused id is swallowed (the regression).
    f = t.update(&.{sample(7, s1.x, s1.y)}, .stageSelect, 0.1);
    try testing.expect(f.selectStage == null);
    // Observe the release, then the same id fires again.
    f = t.update(&.{}, .stageSelect, 0.2);
    try testing.expect(f.selectStage == null);
    f = t.update(&.{sample(7, s1.x, s1.y)}, .stageSelect, 0.3);
    try testing.expectEqual(@as(?u8, 1), f.selectStage);
}

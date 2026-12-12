//! Pure physics: vectors, rects, ball stepping, collision, reflection.
//! No raylib imports — fully unit-testable. See SPEC.md.

const std = @import("std");

pub const Vec2 = struct {
    x: f32 = 0,
    y: f32 = 0,

    pub fn init(x: f32, y: f32) Vec2 {
        return .{ .x = x, .y = y };
    }
};

pub const Rect = struct {
    x: f32 = 0,
    y: f32 = 0,
    w: f32 = 0,
    h: f32 = 0,

    pub fn init(x: f32, y: f32, w: f32, h: f32) Rect {
        return .{ .x = x, .y = y, .w = w, .h = h };
    }

    pub fn contains(self: Rect, p: Vec2) bool {
        return p.x >= self.x and p.x <= self.x + self.w and
            p.y >= self.y and p.y <= self.y + self.h;
    }
};

pub const Collision = struct {
    normal: Vec2,
    depth: f32,
};

pub const Circle = struct {
    center: Vec2 = .{},
    radius: f32 = 0,

    pub fn init(center: Vec2, radius: f32) Circle {
        return .{ .center = center, .radius = radius };
    }
};

/// Circle-vs-circle test. Returns null when not overlapping. The normal
/// points from the circle center toward the ball center.
pub fn ballCircleCollision(center: Vec2, radius: f32, circle: Circle) ?Collision {
    const dx = center.x - circle.center.x;
    const dy = center.y - circle.center.y;
    const dist2 = dx * dx + dy * dy;
    const rsum = radius + circle.radius;
    if (dist2 > rsum * rsum) return null;

    if (dist2 == 0) {
        // Ball center coincides with the circle center: push out upward.
        return .{ .normal = Vec2.init(0, -1), .depth = rsum };
    }

    const dist = @sqrt(dist2);
    return .{
        .normal = Vec2.init(dx / dist, dy / dist),
        .depth = rsum - dist,
    };
}

/// Closest-point circle-vs-rect test. Returns null when not overlapping.
/// Normal points from the rect toward the ball center.
pub fn ballRectCollision(center: Vec2, radius: f32, rect: Rect) ?Collision {
    const cx = std.math.clamp(center.x, rect.x, rect.x + rect.w);
    const cy = std.math.clamp(center.y, rect.y, rect.y + rect.h);
    const dx = center.x - cx;
    const dy = center.y - cy;
    const dist2 = dx * dx + dy * dy;
    if (dist2 > radius * radius) return null;

    if (dist2 == 0) {
        // center inside the rect: push out along the axis of least penetration
        const left = center.x - rect.x;
        const right = rect.x + rect.w - center.x;
        const top = center.y - rect.y;
        const bottom = rect.y + rect.h - center.y;
        const min = @min(@min(left, right), @min(top, bottom));
        if (min == left) return .{ .normal = Vec2.init(-1, 0), .depth = left + radius };
        if (min == right) return .{ .normal = Vec2.init(1, 0), .depth = right + radius };
        if (min == top) return .{ .normal = Vec2.init(0, -1), .depth = top + radius };
        return .{ .normal = Vec2.init(0, 1), .depth = bottom + radius };
    }

    const dist = @sqrt(dist2);
    return .{
        .normal = Vec2.init(dx / dist, dy / dist),
        .depth = radius - dist,
    };
}

/// Mirror `vel` about `normal`.
pub fn reflect(vel: Vec2, normal: Vec2) Vec2 {
    const dot = vel.x * normal.x + vel.y * normal.y;
    return Vec2.init(
        vel.x - 2 * dot * normal.x,
        vel.y - 2 * dot * normal.y,
    );
}

/// Minimum vertical travel after a bounce, as a fraction of ball speed.
/// Keeps trajectories at least 30° from horizontal — the same envelope the
/// paddle bounce uses — so the ball can never ping-pong horizontally.
pub const MinVerticalFrac: f32 = 0.5;

/// After a reflection, guarantee |vel.y| >= MinVerticalFrac * speed while
/// preserving speed and the sign of vel.y. An exactly horizontal ball is
/// nudged upward (toward the bricks).
pub fn enforceMinVertical(vel: *Vec2, speed: f32) void {
    const minVy = speed * MinVerticalFrac;
    if (@abs(vel.y) >= minVy) return;
    const signY: f32 = if (vel.y <= 0) -1 else 1;
    vel.y = signY * minVy;
    const vxMag = @sqrt(@max(0, speed * speed - minVy * minVy));
    const signX: f32 = if (vel.x < 0) -1 else 1;
    vel.x = signX * vxMag;
}

/// Rotate `vel` by `dAngle` radians, preserving speed (chaos curse nudge).
pub fn nudgeAngle(vel: Vec2, dAngle: f32) Vec2 {
    const co = @cos(dAngle);
    const si = @sin(dAngle);
    return Vec2.init(vel.x * co - vel.y * si, vel.x * si + vel.y * co);
}

/// Chaos paddle clamp: guarantee upward travel with at least MinVerticalFrac
/// of the speed as vertical component, preserving speed and the horizontal
/// direction. Used after a chaos-nudged paddle bounce so the ball can never
/// leave the paddle flat or downward.
pub fn enforceUpward(vel: *Vec2, speed: f32) void {
    const minVy = speed * MinVerticalFrac;
    var vy = -@abs(vel.y);
    if (vy > -minVy) vy = -minVy;
    const vxMag = @sqrt(@max(0, speed * speed - vy * vy));
    const signX: f32 = if (vel.x < 0) -1 else 1;
    vel.x = signX * vxMag;
    vel.y = vy;
}

/// Classic Arkanoid paddle bounce: `offset` in [-1, 1] maps to ±60° from
/// vertical, speed preserved.
pub fn paddleBounce(speed: f32, offset: f32) Vec2 {
    const clamped = std.math.clamp(offset, -1, 1);
    const angle = clamped * (@as(f32, std.math.pi) / 3); // 60°
    return Vec2.init(@sin(angle) * speed, -@cos(angle) * speed);
}

/// Distance from point `p` to the segment `a`→`b`. Used to test a projectile
/// against a ball's swept path: the ball can move 30 px in one frame, so a
/// point test at its final position misses projectiles it crossed mid-frame.
pub fn segPointDist(a: Vec2, b: Vec2, p: Vec2) f32 {
    const abx = b.x - a.x;
    const aby = b.y - a.y;
    const apx = p.x - a.x;
    const apy = p.y - a.y;
    const len2 = abx * abx + aby * aby;
    var t: f32 = 0;
    if (len2 > 0) t = std.math.clamp((apx * abx + apy * aby) / len2, 0, 1);
    const dx = apx - abx * t;
    const dy = apy - aby * t;
    return @sqrt(dx * dx + dy * dy);
}

pub const Hit = struct {
    index: usize,
    normal: Vec2,
};

pub const StepResult = struct {
    pos: Vec2,
    vel: Vec2,
    wallHits: u8 = 0,
    hits: [16]Hit = undefined,
    hitCount: usize = 0,
    /// Bumper contacts that actually reflected the ball (a hit is never
    /// recorded while the ball is moving away from the circle, so a single
    /// bounce can't be double-counted across substeps).
    bumperHits: [16]Hit = undefined,
    bumperHitCount: usize = 0,
};

/// Advance a ball by `dt` with substeps fine enough to prevent tunneling.
/// Reflects off the left, right and top world walls and off `brickRects`
/// (index reported in `hits`). Bumpers are static circles: the ball is
/// pushed out along the contact normal and reflected off it (index reported
/// in `bumperHits`); the game applies the speed kick. The bottom is open:
/// the game detects loss.
///
/// `pierce` is parallel to `brickRects`: a flagged brick still reports its
/// hit, but the ball is neither pushed out nor reflected — it flies straight
/// through (fireball). Unflagged bricks behave as before.
pub fn stepBall(
    pos: Vec2,
    vel: Vec2,
    radius: f32,
    dt: f32,
    worldW: f32,
    brickRects: []const Rect,
    pierce: []const bool,
    bumpers: []const Circle,
) StepResult {
    var result = StepResult{ .pos = pos, .vel = vel };
    const speed = @sqrt(vel.x * vel.x + vel.y * vel.y);
    const travel = speed * dt;
    const steps: u32 = @max(1, @as(u32, @intFromFloat(@ceil(travel / radius))));
    const subDt = dt / @as(f32, @floatFromInt(steps));

    var s: u32 = 0;
    while (s < steps) : (s += 1) {
        result.pos.x += result.vel.x * subDt;
        result.pos.y += result.vel.y * subDt;

        var reflected = false;

        // world walls (bottom open)
        if (result.pos.x < radius and result.vel.x < 0) {
            result.pos.x = radius;
            result.vel.x = -result.vel.x;
            result.wallHits += 1;
            reflected = true;
        } else if (result.pos.x > worldW - radius and result.vel.x > 0) {
            result.pos.x = worldW - radius;
            result.vel.x = -result.vel.x;
            result.wallHits += 1;
            reflected = true;
        }
        if (result.pos.y < radius and result.vel.y < 0) {
            result.pos.y = radius;
            result.vel.y = -result.vel.y;
            result.wallHits += 1;
            reflected = true;
        }

        // bricks. A pierced brick (fireball) reports the hit but neither
        // pushes the ball out nor reflects it: the ball flies straight
        // through. Duplicate hits on the same brick across substeps are
        // possible; the game's alive-check makes them idempotent.
        for (brickRects, 0..) |rect, i| {
            const col = ballRectCollision(result.pos, radius, rect) orelse continue;
            if (pierce[i]) {
                if (result.hitCount < result.hits.len) {
                    result.hits[result.hitCount] = .{ .index = i, .normal = col.normal };
                    result.hitCount += 1;
                }
                continue;
            }
            result.pos.x += col.normal.x * col.depth;
            result.pos.y += col.normal.y * col.depth;
            const dot = result.vel.x * col.normal.x + result.vel.y * col.normal.y;
            if (dot < 0) {
                result.vel.x -= 2 * dot * col.normal.x;
                result.vel.y -= 2 * dot * col.normal.y;
                reflected = true;
            }
            if (result.hitCount < result.hits.len) {
                result.hits[result.hitCount] = .{ .index = i, .normal = col.normal };
                result.hitCount += 1;
            }
        }

        // bumpers: static circles. Always push out along the contact normal;
        // reflect (and report the hit) only while moving toward the circle,
        // so one bounce is never counted twice across substeps.
        for (bumpers, 0..) |circ, i| {
            const col = ballCircleCollision(result.pos, radius, circ) orelse continue;
            result.pos.x += col.normal.x * col.depth;
            result.pos.y += col.normal.y * col.depth;
            const dot = result.vel.x * col.normal.x + result.vel.y * col.normal.y;
            if (dot < 0) {
                result.vel.x -= 2 * dot * col.normal.x;
                result.vel.y -= 2 * dot * col.normal.y;
                reflected = true;
                if (result.bumperHitCount < result.bumperHits.len) {
                    result.bumperHits[result.bumperHitCount] = .{ .index = i, .normal = col.normal };
                    result.bumperHitCount += 1;
                }
            }
        }

        // keep bounces at least 30° from horizontal so the ball can never
        // ping-pong between walls
        if (reflected) enforceMinVertical(&result.vel, speed);
    }
    return result;
}

// ------------------------------------------------------------------ tests

test "reflect flips velocity component along normal" {
    const v = reflect(Vec2.init(0, 1), Vec2.init(0, -1));
    try std.testing.expectEqual(@as(f32, 0), v.x);
    try std.testing.expectEqual(@as(f32, -1), v.y);
}

test "paddleBounce center hits straight up, preserves speed" {
    const v = paddleBounce(300, 0);
    try std.testing.expectApproxEqAbs(@as(f32, 0), v.x, 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, -300), v.y, 0.01);
}

test "segPointDist measures distance to a segment" {
    const a = Vec2.init(0, 0);
    const b = Vec2.init(0, 10);
    // perpendicular from a point beside the segment
    try std.testing.expectApproxEqAbs(@as(f32, 3), segPointDist(a, b, Vec2.init(3, 5)), 0.01);
    // beyond the endpoint: clamps to the endpoint distance
    try std.testing.expectApproxEqAbs(@as(f32, 5), segPointDist(a, b, Vec2.init(3, -4)), 0.01);
    // degenerate segment behaves like a point
    try std.testing.expectApproxEqAbs(@as(f32, 0), segPointDist(a, a, a), 0.01);
}

test "paddleBounce edge hits at 60 degrees from vertical" {
    const v = paddleBounce(300, 1);
    try std.testing.expect(v.x > 0);
    try std.testing.expect(v.y < 0);
    const speed = @sqrt(v.x * v.x + v.y * v.y);
    try std.testing.expectApproxEqAbs(@as(f32, 300), speed, 0.01);
    const angle = std.math.atan2(@abs(v.x), @abs(v.y)) * 180.0 / std.math.pi;
    try std.testing.expectApproxEqAbs(@as(f32, 60), angle, 0.5);
}

test "ballRectCollision detects overlap with correct normal" {
    const rect = Rect.init(100, 100, 50, 24);
    const col = ballRectCollision(Vec2.init(125, 96), 7, rect).?;
    try std.testing.expectEqual(@as(f32, 0), col.normal.x);
    try std.testing.expectEqual(@as(f32, -1), col.normal.y);
    try std.testing.expect(ballRectCollision(Vec2.init(125, 50), 7, rect) == null);
}

test "stepBall bounces off world walls" {
    const r = stepBall(Vec2.init(5, 300), Vec2.init(-200, 0), 7, 0.2, 800, &.{}, &.{}, &.{});
    try std.testing.expect(r.wallHits > 0);
    try std.testing.expect(r.vel.x > 0);
    try std.testing.expect(r.pos.x >= 7);
}

test "stepBall does not tunnel through thin bricks at high speed" {
    const brick = Rect.init(400, 300, 10, 24);
    const r = stepBall(Vec2.init(300, 312), Vec2.init(1000, 0), 7, 0.1, 800, &.{brick}, &.{false}, &.{});
    try std.testing.expect(r.hitCount >= 1);
    try std.testing.expectEqual(@as(usize, 0), r.hits[0].index);
    try std.testing.expect(r.vel.x < 0);
}

test "stepBall pierces flagged bricks: the hit is recorded and the ball flies through" {
    const brick = Rect.init(400, 300, 50, 24);
    // flagged: the hit is recorded, but the ball is neither pushed out nor
    // reflected — it keeps climbing straight through.
    const r = stepBall(.init(425, 340), .init(0, -400), 7, 0.1, 800, &.{brick}, &.{true}, &.{});
    try std.testing.expect(r.hitCount >= 1);
    try std.testing.expectEqual(@as(usize, 0), r.hits[0].index);
    try std.testing.expect(r.vel.y < 0);
    try std.testing.expectApproxEqAbs(@as(f32, 300), r.pos.y, 0.01); // full travel, no push-out

    // the same brick unflagged bounces the ball as before
    const r2 = stepBall(.init(425, 340), .init(0, -400), 7, 0.1, 800, &.{brick}, &.{false}, &.{});
    try std.testing.expect(r2.hitCount >= 1);
    try std.testing.expect(r2.vel.y > 0);
}

test "shallow ball is redirected after a wall bounce" {
    const speed: f32 = 400;
    // nearly horizontal, moving right and slightly down toward the right wall
    const r = stepBall(Vec2.init(790, 300), Vec2.init(speed, 0.05 * speed), 7, 0.1, 800, &.{}, &.{}, &.{});
    try std.testing.expect(r.wallHits > 0);
    const s = @sqrt(r.vel.x * r.vel.x + r.vel.y * r.vel.y);
    try std.testing.expectApproxEqAbs(speed, s, 0.5);
    try std.testing.expect(@abs(r.vel.y) >= speed * MinVerticalFrac - 0.5);
    try std.testing.expect(r.vel.y > 0); // downward sign preserved
}

test "perfectly horizontal ball is nudged upward after a wall bounce" {
    const speed: f32 = 400;
    const r = stepBall(Vec2.init(790, 300), Vec2.init(speed, 0), 7, 0.1, 800, &.{}, &.{}, &.{});
    try std.testing.expect(r.wallHits > 0);
    try std.testing.expect(r.vel.y < 0); // defaults toward the bricks
    try std.testing.expectApproxEqAbs(-speed * MinVerticalFrac, r.vel.y, 0.5);
}

test "shallow ball is redirected after a brick side hit" {
    const speed: f32 = 400;
    const brick = Rect.init(400, 290, 50, 24);
    const r = stepBall(Vec2.init(370, 300), Vec2.init(speed, 0.05 * speed), 7, 0.1, 800, &.{brick}, &.{false}, &.{});
    try std.testing.expect(r.hitCount >= 1);
    const s = @sqrt(r.vel.x * r.vel.x + r.vel.y * r.vel.y);
    try std.testing.expectApproxEqAbs(speed, s, 0.5);
    try std.testing.expect(@abs(r.vel.y) >= speed * MinVerticalFrac - 0.5);
    try std.testing.expect(r.vel.x < 0); // bounced back left
}

test "steep trajectory is unaffected by the clamp" {
    const r = stepBall(Vec2.init(790, 300), Vec2.init(280, 280), 7, 0.1, 800, &.{}, &.{}, &.{});
    try std.testing.expect(r.wallHits > 0);
    try std.testing.expectApproxEqAbs(@as(f32, 280), @abs(r.vel.y), 0.5);
    try std.testing.expect(r.vel.x < 0);
}

test "nudgeAngle rotates the velocity and preserves speed" {
    const v = nudgeAngle(Vec2.init(300, 0), 0.25);
    try std.testing.expectApproxEqAbs(@as(f32, 300), @sqrt(v.x * v.x + v.y * v.y), 0.01);
    try std.testing.expect(v.y > 0); // screen coords: a positive angle swings an eastward ball downward
    // a full turn is a no-op
    const w = nudgeAngle(Vec2.init(120, -200), std.math.tau);
    try std.testing.expectApproxEqAbs(@as(f32, 120), w.x, 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, -200), w.y, 0.01);
}

test "ballCircleCollision detects overlap with the correct normal" {
    const circ = Circle.init(.init(100, 100), 20);
    // Ball left of the circle, overlapping: the normal points from the
    // circle center toward the ball center.
    const col = ballCircleCollision(.init(78, 100), 7, circ).?;
    try std.testing.expectApproxEqAbs(@as(f32, -1), col.normal.x, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 0), col.normal.y, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 5), col.depth, 0.001); // 27 - 22
    // Out of reach: no collision.
    try std.testing.expect(ballCircleCollision(.init(50, 100), 7, circ) == null);
}

test "stepBall reflects off a bumper about the contact normal" {
    const circ = Circle.init(.init(400, 300), 20);
    // Head-on: ball straight below the circle, moving up. It must bounce
    // straight back down with its speed preserved.
    const head = stepBall(.init(400, 340), .init(0, -400), 7, 0.05, 800, &.{}, &.{}, &.{circ});
    try std.testing.expectEqual(@as(usize, 1), head.bumperHitCount);
    try std.testing.expectEqual(@as(usize, 0), head.bumperHits[0].index);
    try std.testing.expect(head.vel.y > 0);
    try std.testing.expectApproxEqAbs(@as(f32, 400), @sqrt(head.vel.x * head.vel.x + head.vel.y * head.vel.y), 0.5);

    // Angled: ball approaching from the lower-left at 45 degrees along the
    // center line reflects mirror-like about the contact normal.
    const d = 0.70710678;
    const ang = stepBall(
        .init(400 - 40 * d, 300 + 40 * d),
        .init(400 * d, -400 * d),
        7,
        0.05,
        800,
        &.{},
        &.{},
        &.{circ},
    );
    try std.testing.expectEqual(@as(usize, 1), ang.bumperHitCount);
    try std.testing.expectApproxEqAbs(-400 * d, ang.vel.x, 1.0);
    try std.testing.expectApproxEqAbs(400 * d, ang.vel.y, 1.0);
}

test "ball never rests inside a bumper across frames" {
    const circ = Circle.init(.init(400, 300), 20);
    // Start deep inside the circle, moving toward its center: the push-out
    // must eject the ball to the contact distance on the very first step,
    // and no later frame may leave it inside.
    var pos = Vec2.init(400, 310);
    var vel = Vec2.init(0, -400);
    var i: usize = 0;
    while (i < 30) : (i += 1) {
        const r = stepBall(pos, vel, 7, 0.016, 800, &.{}, &.{}, &.{circ});
        pos = r.pos;
        vel = r.vel;
        const dx = pos.x - 400;
        const dy = pos.y - 300;
        try std.testing.expect(@sqrt(dx * dx + dy * dy) >= 27 - 0.01);
    }
}

test "enforceUpward forces upward travel with the minimum vertical component" {
    // shallow downward ball: flipped upward and lifted to the minimum
    var v = Vec2.init(280, 120);
    enforceUpward(&v, 300);
    try std.testing.expect(v.y < 0);
    try std.testing.expect(@abs(v.y) >= 300 * MinVerticalFrac - 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, 300), @sqrt(v.x * v.x + v.y * v.y), 0.01);
    try std.testing.expect(v.x > 0); // horizontal direction preserved

    // already-compliant upward travel is left alone
    var w = Vec2.init(165.83, -250);
    enforceUpward(&w, 300);
    try std.testing.expectApproxEqAbs(@as(f32, -250), w.y, 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, 165.83), w.x, 0.01);

    // straight down: becomes a 30-degree-ish upward launch, speed preserved
    var d = Vec2.init(0, -300);
    enforceUpward(&d, 300);
    try std.testing.expectApproxEqAbs(@as(f32, -300), d.y, 0.01);
    try std.testing.expectEqual(@as(f32, 0), d.x);
}
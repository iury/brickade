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
fn enforceMinVertical(vel: *Vec2, speed: f32) void {
    const minVy = speed * MinVerticalFrac;
    if (@abs(vel.y) >= minVy) return;
    const signY: f32 = if (vel.y <= 0) -1 else 1;
    vel.y = signY * minVy;
    const vxMag = @sqrt(@max(0, speed * speed - minVy * minVy));
    const signX: f32 = if (vel.x < 0) -1 else 1;
    vel.x = signX * vxMag;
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
};

/// Advance a ball by `dt` with substeps fine enough to prevent tunneling.
/// Reflects off the left, right and top world walls and off `brickRects`
/// (index reported in `hits`). The bottom is open: the game detects loss.
pub fn stepBall(
    pos: Vec2,
    vel: Vec2,
    radius: f32,
    dt: f32,
    worldW: f32,
    brickRects: []const Rect,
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

        // bricks
        for (brickRects, 0..) |rect, i| {
            const col = ballRectCollision(result.pos, radius, rect) orelse continue;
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
    const r = stepBall(Vec2.init(5, 300), Vec2.init(-200, 0), 7, 0.2, 800, &.{});
    try std.testing.expect(r.wallHits > 0);
    try std.testing.expect(r.vel.x > 0);
    try std.testing.expect(r.pos.x >= 7);
}

test "stepBall does not tunnel through thin bricks at high speed" {
    const brick = Rect.init(400, 300, 10, 24);
    const r = stepBall(Vec2.init(300, 312), Vec2.init(1000, 0), 7, 0.1, 800, &.{brick});
    try std.testing.expect(r.hitCount >= 1);
    try std.testing.expectEqual(@as(usize, 0), r.hits[0].index);
    try std.testing.expect(r.vel.x < 0);
}

test "shallow ball is redirected after a wall bounce" {
    const speed: f32 = 400;
    // nearly horizontal, moving right and slightly down toward the right wall
    const r = stepBall(Vec2.init(790, 300), Vec2.init(speed, 0.05 * speed), 7, 0.1, 800, &.{});
    try std.testing.expect(r.wallHits > 0);
    const s = @sqrt(r.vel.x * r.vel.x + r.vel.y * r.vel.y);
    try std.testing.expectApproxEqAbs(speed, s, 0.5);
    try std.testing.expect(@abs(r.vel.y) >= speed * MinVerticalFrac - 0.5);
    try std.testing.expect(r.vel.y > 0); // downward sign preserved
}

test "perfectly horizontal ball is nudged upward after a wall bounce" {
    const speed: f32 = 400;
    const r = stepBall(Vec2.init(790, 300), Vec2.init(speed, 0), 7, 0.1, 800, &.{});
    try std.testing.expect(r.wallHits > 0);
    try std.testing.expect(r.vel.y < 0); // defaults toward the bricks
    try std.testing.expectApproxEqAbs(-speed * MinVerticalFrac, r.vel.y, 0.5);
}

test "shallow ball is redirected after a brick side hit" {
    const speed: f32 = 400;
    const brick = Rect.init(400, 290, 50, 24);
    const r = stepBall(Vec2.init(370, 300), Vec2.init(speed, 0.05 * speed), 7, 0.1, 800, &.{brick});
    try std.testing.expect(r.hitCount >= 1);
    const s = @sqrt(r.vel.x * r.vel.x + r.vel.y * r.vel.y);
    try std.testing.expectApproxEqAbs(speed, s, 0.5);
    try std.testing.expect(@abs(r.vel.y) >= speed * MinVerticalFrac - 0.5);
    try std.testing.expect(r.vel.x < 0); // bounced back left
}

test "steep trajectory is unaffected by the clamp" {
    const r = stepBall(Vec2.init(790, 300), Vec2.init(280, 280), 7, 0.1, 800, &.{});
    try std.testing.expect(r.wallHits > 0);
    try std.testing.expectApproxEqAbs(@as(f32, 280), @abs(r.vel.y), 0.5);
    try std.testing.expect(r.vel.x < 0);
}
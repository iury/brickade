//! Handcrafted ASCII levels + comptime parser. No raylib imports.
//! Chars: '.' empty, 'X' 1-hit, 'Y' 2-hit, 'S' steel, 'E' explosive,
//! 'M' moving (slides in same-row groups), 'G' gift (guaranteed drop),
//! 'O' bumper (indestructible bouncer).

const std = @import("std");

pub const BrickKind = enum {
    standard,
    tough,
    steel,
    explosive,
    moving,
    gift,
    bumper,
};

pub const BrickDef = struct {
    kind: BrickKind,
    col: u8,
    row: u8,
};

pub const MAX_COLS: usize = 15;
pub const MAX_ROWS: usize = 8;
pub const MAX_BRICKS: usize = MAX_COLS * MAX_ROWS;
pub const LEVEL_COUNT: usize = 16;

pub const LevelData = struct {
    count: usize = 0,
    bricks: [MAX_BRICKS]BrickDef = undefined,
};

fn parseLevel(comptime rows: []const []const u8) LevelData {
    var data = LevelData{};
    for (rows, 0..) |row, r| {
        for (row, 0..) |c, col| {
            const kind: BrickKind = switch (c) {
                'X' => .standard,
                'Y' => .tough,
                'S' => .steel,
                'E' => .explosive,
                'M' => .moving,
                'G' => .gift,
                'O' => .bumper,
                else => continue,
            };
            data.bricks[data.count] = .{
                .kind = kind,
                .col = @intCast(col),
                .row = @intCast(r),
            };
            data.count += 1;
        }
    }
    return data;
}

// Level layouts (M7): L1-3 teach the brick roster on 3 rows; bosses sit at
// 4, 8, 12 and 16 (empty levels — the fight arrives via bossFight); L5-7
// introduce moving, gift and bumper bricks on 4-5 rows; L9-15 are the
// hardest mixes and gauntlets on 6-8 rows.

const level1 = [_][]const u8{
    "XXX...XXX...XXX",
    "XXXXXXXXXXXXXXX",
    "XXX...XXX...XXX",
};

const level2 = [_][]const u8{
    "SYYYYYYYYYYYYYS",
    "YY.X.X.X.X.X.YY",
    "..Y.Y.Y.Y.Y.Y..",
};

const level3 = [_][]const u8{
    "XXEXXXXXXXXXEXX",
    "EYYYYYYYYYYYYYE",
    "S.X.X.X.X.X.X.S",
};

// L5 — moving-brick showcase: two wide M runs with wall clearance, framed
// by static rows. The runs slide until the walls turn them around.
const level5 = [_][]const u8{
    "..MMMMMMMMMMM..",
    "XXXXX.X.X.XXXXX",
    "..MMMMMMMMMMM..",
    "XXXXX.X.X.XXXXX",
};

// L6 — gift bricks: guaranteed drops under a tough wall, steel anchors at
// the bottom.
const level6 = [_][]const u8{
    "GGG.GGG.GGG.GGG",
    "XXX.XXX.XXX.XXX",
    "YYY.YYY.YYY.YYY",
    "SS...SS...SS...",
};

// L7 — bumpers + moving/gift mixes: the M runs rattle against the bumper
// pair that anchors the middle of the row.
const level7 = [_][]const u8{
    "MMMM..OO..MMMMM",
    "GGG.GGG.GGG.GGG",
    "..OO.......OO..",
    "XXXXX.XXX.XXXXX",
    "YYY...YYY...YYY",
};

// L9 — hardest mix: steel-anchored movers, gift and bumper rows, explosive
// seams, and a steel-framed tough wall (the L2 pattern, deeper in).
const level9 = [_][]const u8{
    "SMMMMMMMMM.MMMM",
    "G..G..G..G..G..",
    "OO.OOO.OOO.OO..",
    "YYEYYEYYEYYEYYE",
    "XXXXX.XXX.XXXXX",
    "SYYYYYYYYYYYYYS",
};

// L10 — hardest mix: three chasing mover groups, explosive seams, a gift
// pair, a steel lattice, and the full L3 wall.
const level10 = [_][]const u8{
    "MMM...MMM...MMM",
    "XXXEEXXXEEXXXEE",
    "GGGG.....GGGG..",
    "YYYYYYYYYYYYYYY",
    "S.S.S.S.S.S.S.S",
    "EYYYYYYYYYYYYYE",
    "XXMMXXXXXMMXXXX",
};

// L11 — hardest mix: the 8-row wall. Five mover runs, a full gift row,
// steel anchors, a full tough row, explosive rows and a steel floor.
const level11 = [_][]const u8{
    "MM.MMM.MM.MMM.M",
    "GGGGGGGGGGGGGGG",
    "SS...S...S...SS",
    "YYYYYYYYYYYYYYY",
    "EEEEE.EEEE.EEEE",
    "XXXXXXXXXXXXXXX",
    "YYY.YYYYY.YYY.Y",
    "SSSS.......SSSS",
};

// L13 — gauntlet: movers caged in steel cells, a gift/explosive rain, a
// solid wall, a bumper pinball row, explosive seams and moving pairs.
const level13 = [_][]const u8{
    "SMMSMMMSMMMSMMM",
    "GEGEGEGEGEGEGEG",
    "XXXXXXXXXXXXXXX",
    "O.O.O.O.O.O.O.O",
    "YYYYYYEEEYYYYYY",
    "EEE...EEE...EEE",
    "MMXXXMMXXXMMXXX",
};

// L14 — gauntlet: three mover groups, a gift pair, a steel/tough lattice,
// a solid wall, a bumper row, a full tough wall, explosive seams and a
// steel-framed row of lone movers.
const level14 = [_][]const u8{
    "MM..MMMM..MMMM.",
    ".GGGG.....GGGG.",
    "SSYYSSYYSSYYSSY",
    "XXXXXXXXXXXXXXX",
    ".OO...OO...OO..",
    "YYYYYYYYYYYYYYY",
    "EEEEXXXXXXXEEEE",
    "S.M.M.M.M.M.M.M",
};

// L15 — gauntlet: the pre-final wall. Three chasing mover groups, a full
// gift row, explosive seams, steel anchors, a bumper trio, a tough wall
// with gaps, and movers woven into the explosive floor.
const level15 = [_][]const u8{
    "MMMMM.MMMMM.MMM",
    "GGGGGGGGGGGGGGG",
    "YYYEEEYYYEEEYYY",
    "SS..SS..SS..SS.",
    "XX.XXX.XXX.XX.X",
    "OOO...OOO...OOO",
    "YYYY.YYYYY.YYYY",
    "MMEEEEE.MMEEEEE",
};

/// Parsed at comptime from the ASCII tables above. Boss levels (4, 8, 12,
/// 16) are empty: the fight carries the level. The branch quota covers the
/// 16-level comptime parse (each row loop counts as backwards branches).
pub const levelData: [LEVEL_COUNT]LevelData = blk: {
    @setEvalBranchQuota(10000);
    break :blk .{
        parseLevel(&level1),
        parseLevel(&level2),
        parseLevel(&level3),
        .{}, // L4 — boss 1
        parseLevel(&level5),
        parseLevel(&level6),
        parseLevel(&level7),
        .{}, // L8 — boss 2
        parseLevel(&level9),
        parseLevel(&level10),
        parseLevel(&level11),
        .{}, // L12 — boss 3
        parseLevel(&level13),
        parseLevel(&level14),
        parseLevel(&level15),
        .{}, // L16 — boss 4
    };
};

/// Boss levels and their fight, by 0-based level index: bosses sit at
/// levels 4, 8, 12 and 16, and fight N stacks every mechanic of fights
/// 1..N-1 plus its own (the gates live in game.zig). null on brick levels.
pub fn bossFight(index: usize) ?u8 {
    if (index % 4 != 3 or index >= LEVEL_COUNT) return null;
    return @intCast(index / 4 + 1);
}

// ---------------------------------------------------------------- par times

/// Average px the ball travels per brick hit — the calibration behind the
/// par times: a clean Normal run lands near the estimate before slack.
pub const PathPerHitPx: f32 = 420;

/// Slack on top of the estimate (~15%): the speedrun medal must not
/// require a perfect run.
pub const ParSlack: f32 = 1.15;

/// Hits needed to clear a level: tough bricks take two hits, explosives
/// chain (0.8 of a hit each — the blast clears the neighbours), steel and
/// bumpers are indestructible and never count.
pub fn hitsNeeded(level: LevelData) f32 {
    var hits: f32 = 0;
    for (level.bricks[0..level.count]) |b| {
        hits += switch (b.kind) {
            .tough => 2,
            .steel, .bumper => 0,
            .explosive => 0.8,
            .standard, .moving, .gift => 1,
        };
    }
    return hits;
}

/// Estimated clear time in seconds: hits x average travel per hit / ball
/// speed, with ParSlack on top. Pass the baseline ball speed (game.zig
/// BaseBallSpeed — the same for every difficulty and level).
pub fn estimatedClearSeconds(hits: f32, ballSpeed: f32) f32 {
    return hits * PathPerHitPx / ballSpeed * ParSlack;
}

/// Par times (seconds) for the time bonus and the Speedrun medal, per
/// level: flat hand-tuned bands — L1-L8 = 90 s, L9-L15 = 120 s, the
/// final boss = 180 s. The estimator above stays as the sanity floor:
/// a test (game.zig) asserts every par covers the estimated clear time.
pub const parTimes: [LEVEL_COUNT]f32 = .{
    90,  90,  90,  90,  90,  90,  90,  90,
    120, 120, 120, 120, 120, 120, 120, 180,
};

// ------------------------------------------------------------------ tests

test "level 1 is basic 1-hit bricks only" {
    const lvl = levelData[0];
    try std.testing.expect(lvl.count > 0);
    for (lvl.bricks[0..lvl.count]) |b| {
        try std.testing.expectEqual(BrickKind.standard, b.kind);
    }
}

test "level 2 introduces tough and steel bricks" {
    var hasTough = false;
    var hasSteel = false;
    for (levelData[1].bricks[0..levelData[1].count]) |b| {
        if (b.kind == .tough) hasTough = true;
        if (b.kind == .steel) hasSteel = true;
    }
    try std.testing.expect(hasTough);
    try std.testing.expect(hasSteel);
}

test "level 3 introduces explosive bricks" {
    var hasExplosive = false;
    for (levelData[2].bricks[0..levelData[2].count]) |b| {
        if (b.kind == .explosive) hasExplosive = true;
    }
    try std.testing.expect(hasExplosive);
}

test "sixteen levels: bosses at 4, 8, 12 and 16 carry no bricks" {
    try std.testing.expectEqual(@as(usize, 16), LEVEL_COUNT);
    // boss levels: empty, mapped onto the four stacked fights
    for ([_]usize{ 3, 7, 11, 15 }) |i| {
        try std.testing.expectEqual(@as(?u8, @intCast(i / 4 + 1)), bossFight(i));
        try std.testing.expectEqual(@as(usize, 0), levelData[i].count);
    }
    // brick levels: no boss, and at least one brick to clear
    try std.testing.expectEqual(@as(?u8, null), bossFight(0));
    try std.testing.expectEqual(@as(?u8, null), bossFight(4));
    try std.testing.expectEqual(@as(?u8, null), bossFight(14));
    for (levelData, 0..) |lvl, i| {
        if (bossFight(i) == null) try std.testing.expect(lvl.count > 0);
    }
}

test "row progression: basics 3 rows, mid levels 4-5, late levels 6-8" {
    const maxRowOf = struct {
        fn of(i: usize) u8 {
            var m: u8 = 0;
            for (levelData[i].bricks[0..levelData[i].count]) |b| m = @max(m, b.row);
            return m;
        }
    }.of;
    // L1-3: three rows
    for ([_]usize{ 0, 1, 2 }) |i| try std.testing.expect(maxRowOf(i) <= 2);
    // L5-7 (mid): four to five rows
    for ([_]usize{ 4, 5, 6 }) |i| {
        try std.testing.expect(maxRowOf(i) >= 3);
        try std.testing.expect(maxRowOf(i) <= 4);
    }
    // L9-11, L13-15 (late): six to eight rows
    for ([_]usize{ 8, 9, 10, 12, 13, 14 }) |i| {
        try std.testing.expect(maxRowOf(i) >= 5);
        try std.testing.expect(maxRowOf(i) <= 7);
    }
}

test "L5 introduces moving bricks, L6 gift bricks, L7 bumpers and mixes" {
    const has = struct {
        fn of(i: usize, k: BrickKind) bool {
            for (levelData[i].bricks[0..levelData[i].count]) |b| {
                if (b.kind == k) return true;
            }
            return false;
        }
    }.of;
    try std.testing.expect(has(4, .moving));
    try std.testing.expect(has(5, .gift));
    try std.testing.expect(has(6, .bumper));
    try std.testing.expect(has(6, .moving));
    try std.testing.expect(has(6, .gift));
}

test "every brick level has at least one destructible brick" {
    // a steel/bumper-only level could never clear: the clear check counts
    // destructible bricks only
    for (levelData, 0..) |lvl, i| {
        if (bossFight(i) != null) continue;
        var destructible = false;
        for (lvl.bricks[0..lvl.count]) |b| {
            if (b.kind != .steel and b.kind != .bumper) destructible = true;
        }
        try std.testing.expect(destructible);
    }
}

test "all parsed bricks are within grid bounds" {
    for (levelData) |lvl| {
        try std.testing.expect(lvl.count <= MAX_BRICKS);
        for (lvl.bricks[0..lvl.count]) |b| {
            try std.testing.expect(b.col < MAX_COLS);
            try std.testing.expect(b.row < MAX_ROWS);
        }
    }
}

test "par times: sixteen positive entries, boss pars above the floor" {
    try std.testing.expectEqual(@as(usize, 16), parTimes.len);
    for (parTimes) |p| try std.testing.expect(p > 0);
    // boss pars are hand-set playtest values; sanity floor
    for ([_]usize{ 3, 7, 11, 15 }) |i| try std.testing.expect(parTimes[i] >= 60);
}

test "hitsNeeded weights tough, explosive and indestructible bricks" {
    const lvl = parseLevel(&.{"XYESEO"});
    // 1 + 2 + 0.8 + 0 + 0.8 + 0
    try std.testing.expectApproxEqAbs(@as(f32, 4.6), hitsNeeded(lvl), 0.001);
}

test "estimatedClearSeconds scales with hits and applies the slack" {
    try std.testing.expectApproxEqAbs(@as(f32, 0), estimatedClearSeconds(0, 380), 0.001);
    const raw = 10 * PathPerHitPx / 380;
    try std.testing.expectApproxEqAbs(raw * ParSlack, estimatedClearSeconds(10, 380), 0.001);
    // a faster ball clears the same level in half the time
    try std.testing.expectApproxEqAbs(raw * ParSlack / 2, estimatedClearSeconds(10, 760), 0.001);
}

test "parser recognizes moving and gift bricks" {
    const lvl = parseLevel(&.{"MG.S"});
    try std.testing.expectEqual(@as(usize, 3), lvl.count);
    try std.testing.expectEqual(BrickKind.moving, lvl.bricks[0].kind);
    try std.testing.expectEqual(BrickKind.gift, lvl.bricks[1].kind);
    try std.testing.expectEqual(BrickKind.steel, lvl.bricks[2].kind);
    try std.testing.expectEqual(@as(u8, 0), lvl.bricks[0].col);
    try std.testing.expectEqual(@as(u8, 1), lvl.bricks[1].col);
    try std.testing.expectEqual(@as(u8, 3), lvl.bricks[2].col);
}

test "parser recognizes bumper bricks" {
    const lvl = parseLevel(&.{"XO"});
    try std.testing.expectEqual(@as(usize, 2), lvl.count);
    try std.testing.expectEqual(BrickKind.standard, lvl.bricks[0].kind);
    try std.testing.expectEqual(BrickKind.bumper, lvl.bricks[1].kind);
}

test "parser skips unknown chars as before" {
    const lvl = parseLevel(&.{"XZQY"});
    try std.testing.expectEqual(@as(usize, 2), lvl.count);
    try std.testing.expectEqual(BrickKind.standard, lvl.bricks[0].kind);
    try std.testing.expectEqual(BrickKind.tough, lvl.bricks[1].kind);
}

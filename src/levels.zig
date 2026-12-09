//! Handcrafted ASCII levels + comptime parser. No raylib imports.
//! Chars: '.' empty, 'X' 1-hit, 'Y' 2-hit, 'S' steel, 'E' explosive.

const std = @import("std");

pub const BrickKind = enum {
    standard,
    tough,
    steel,
    explosive,
};

pub const BrickDef = struct {
    kind: BrickKind,
    col: u8,
    row: u8,
};

pub const MAX_COLS: usize = 15;
pub const MAX_ROWS: usize = 8;
pub const MAX_BRICKS: usize = MAX_COLS * MAX_ROWS;
pub const LEVEL_COUNT: usize = 5;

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

const level4 = [_][]const u8{
    "SEYSEYSEYSEYSEY",
    "YEXYE.Y.E.YEXYE",
    ".S.S.S.S.S.S.S.",
};

/// Parsed at comptime from the ASCII tables above.
pub const levelData: [LEVEL_COUNT]LevelData = .{
    parseLevel(&level1),
    parseLevel(&level2),
    parseLevel(&level3),
    parseLevel(&level4),
    .{},
};

/// Par times (seconds) for the time bonus, per level.
pub const parTimes: [LEVEL_COUNT]f32 = .{ 60, 75, 90, 105, 120 };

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

test "boss level has no bricks" {
    try std.testing.expectEqual(@as(usize, 0), levelData[4].count);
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

test "par times match spec" {
    try std.testing.expectEqualSlices(f32, &.{ 60, 75, 90, 105, 120 }, &parTimes);
}
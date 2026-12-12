//! Persistence data model + JSON codec. Pure: no raylib, no I/O. main.zig
//! owns the backends (native: JSON file in the XDG data dir; wasm:
//! localStorage via the jslib shim) and hands the JSON text here. A missing
//! or corrupt file degrades to a fresh default Save — persistence must never
//! brick the game.

const std = @import("std");

/// Fixed medal capacity per difficulty. The full progression is 16 levels
/// (plan M7); slots beyond the shipped level count simply stay false.
pub const LevelSlots: usize = 16;

/// One medal set per difficulty, indexed by `@backingInt(game.Difficulty)`:
/// 0 = easy, 1 = normal, 2 = hard. Kept as a plain count so this module
/// stays independent of game.zig (which imports it).
pub const DiffCount: usize = 3;

/// Per-difficulty medals: Speedrun (cleared under par) and Flawless (no
/// ball lost) per level slot, plus Champion for beating the final boss.
pub const Medal = struct {
    speedrun: [LevelSlots]bool = std.mem.zeroes([LevelSlots]bool),
    flawless: [LevelSlots]bool = std.mem.zeroes([LevelSlots]bool),
    champion: bool = false,
};

pub const Save = struct {
    version: u8 = 1,
    highScore: i64 = 0,
    medals: [DiffCount]Medal = .{ .{}, .{}, .{} },
};

/// Serialize a Save to JSON (allocator-backed; caller owns the slice).
pub fn serialize(allocator: std.mem.Allocator, save: Save) ![]u8 {
    return std.json.Stringify.valueAlloc(allocator, save, .{});
}

/// Parse JSON text into a Save. Anything malformed — not JSON, wrong
/// version, truncated or out-of-range fields — yields a fresh default Save
/// instead of an error: a corrupt file must never brick the game.
pub fn parse(allocator: std.mem.Allocator, text: []const u8) !Save {
    var parsed = std.json.parseFromSlice(Save, allocator, text, .{
        .ignore_unknown_fields = true,
    }) catch return .{};
    defer parsed.deinit();
    const s = parsed.value;
    if (s.version != 1) return .{};
    if (s.highScore < 0) return .{};
    return s;
}

// ------------------------------------------------------------------ tests

const testing = std.testing;

fn filled() Save {
    var s = Save{};
    s.highScore = 12345;
    s.medals[1].speedrun[0] = true;
    s.medals[1].speedrun[15] = true;
    s.medals[1].flawless[3] = true;
    s.medals[1].champion = true;
    s.medals[2].flawless[7] = true;
    return s;
}

test "save round-trips through JSON" {
    const s = filled();
    const json = try serialize(testing.allocator, s);
    defer testing.allocator.free(json);
    const back = try parse(testing.allocator, json);
    try testing.expectEqual(s.highScore, back.highScore);
    try testing.expectEqualSlices(bool, &s.medals[1].speedrun, &back.medals[1].speedrun);
    try testing.expectEqualSlices(bool, &s.medals[1].flawless, &back.medals[1].flawless);
    try testing.expectEqual(s.medals[1].champion, back.medals[1].champion);
    try testing.expectEqualSlices(bool, &s.medals[2].flawless, &back.medals[2].flawless);
}

test "medals are isolated per difficulty" {
    const s = filled(); // only normal (slot 1) and hard (slot 2) carry flags
    const json = try serialize(testing.allocator, s);
    defer testing.allocator.free(json);
    const back = try parse(testing.allocator, json);
    // Easy came back completely empty…
    const empty: Medal = .{};
    try testing.expectEqual(empty, back.medals[0]);
    // …while the others kept their flags.
    try testing.expect(back.medals[1].speedrun[0]);
    try testing.expect(back.medals[1].champion);
    try testing.expect(back.medals[2].flawless[7]);
    try testing.expect(!back.medals[2].champion);
}

test "empty text parses to a fresh save" {
    const s = try parse(testing.allocator, "");
    try testing.expectEqual(Save{}, s);
}

test "corrupt text parses to a fresh save" {
    const s = try parse(testing.allocator, "{{{ not json");
    try testing.expectEqual(Save{}, s);
    const s2 = try parse(testing.allocator, "[1,2,3]");
    try testing.expectEqual(Save{}, s2);
    // Truncated halfway through a valid document.
    const json = try serialize(testing.allocator, filled());
    defer testing.allocator.free(json);
    const s3 = try parse(testing.allocator, json[0 .. json.len / 2]);
    try testing.expectEqual(Save{}, s3);
}

test "wrong version or negative high score falls back to defaults" {
    const s = try parse(testing.allocator, "{\"version\":2,\"highScore\":10}");
    try testing.expectEqual(Save{}, s);
    const s2 = try parse(testing.allocator, "{\"version\":1,\"highScore\":-5}");
    try testing.expectEqual(Save{}, s2);
}

test "unknown fields are ignored (forward compatible)" {
    const s = try parse(testing.allocator, "{\"version\":1,\"highScore\":7,\"future\":true}");
    try testing.expectEqual(@as(i64, 7), s.highScore);
}

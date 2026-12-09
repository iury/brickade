//! Procedural audio DSP: SFX generation. Music is embedded CC0 tracks decoded
//! by raylib (see audio.zig and src/music/CREDITS.txt).
//! Pure Zig (no raylib) — audio.zig wires the output into raylib. See SPEC.md.

const std = @import("std");
const math = std.math;

pub const SampleRate: u32 = 22050;

pub const SfxKind = enum {
    brickHit,
    steelClank,
    paddleBounce,
    wallBounce,
    laser,
    capsuleCatch,
    ballLost,
    explosion,
    bossHit,
    levelClear,
    gameOver,
    victory,
    menuMove,
    bossShot,
};

fn sfxDur(kind: SfxKind) f32 {
    return switch (kind) {
        .brickHit => 0.08,
        .steelClank => 0.10,
        .paddleBounce => 0.06,
        .wallBounce => 0.05,
        .laser => 0.12,
        .capsuleCatch => 0.10,
        .ballLost => 0.35,
        .explosion => 0.40,
        .bossHit => 0.15,
        .levelClear => 0.60,
        .gameOver => 0.70,
        .victory => 0.90,
        .menuMove => 0.06,
        .bossShot => 0.14,
    };
}

/// Total samples of the generated effect (for buffer sizing).
pub fn sfxSampleCount(kind: SfxKind) usize {
    return @intFromFloat(@round(sfxDur(kind) * @as(f32, @floatFromInt(SampleRate))));
}

const SfxState = struct {
    phase: f32 = 0,
    noise: u32,

    /// xorshift32 -> [-1, 1)
    fn n(self: *SfxState) f32 {
        var x = self.noise;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.noise = x;
        return @as(f32, @floatFromInt(x)) / 2147483648.0 - 1.0;
    }

    /// Advance oscillator phase by freq/SampleRate, return wrapped phase.
    fn advance(self: *SfxState, freq: f32) f32 {
        self.phase += freq / @as(f32, @floatFromInt(SampleRate));
        return self.phase - @floor(self.phase);
    }
};

/// Generate `kind` into `buf` (i16 mono). Returns the number of samples
/// written (never more than `buf.len`).
pub fn genSfx(kind: SfxKind, buf: []i16) usize {
    const count = sfxSampleCount(kind);
    const sr = @as(f32, @floatFromInt(SampleRate));
    const dur = sfxDur(kind);
    var st = SfxState{ .noise = @as(u32, @backingInt(kind)) *% 0x9e3779b9 +% 0x1234567 };
    var lp: f32 = 0; // one-pole lowpass state (explosion)
    var i: usize = 0;
    while (i < count and i < buf.len) : (i += 1) {
        const t = @as(f32, @floatFromInt(i)) / sr;
        var s: f32 = 0;
        switch (kind) {
            .brickHit => {
                const f: f32 = 700 - 200 * (t / dur);
                s = pulse(0.5, st.advance(f)) * @exp(-t * 40) + st.n() * @exp(-t * 90) * 0.3;
            },
            .steelClank => {
                s = (pulse(0.125, st.advance(2500)) + 0.7 * pulse(0.125, st.advance(3720))) *
                    @exp(-t * 28) + st.n() * @exp(-t * 70) * 0.25;
            },
            .paddleBounce => {
                const f: f32 = 320 + 500 * (t / dur);
                s = pulse(0.5, st.advance(f)) * @exp(-t * 45);
            },
            .wallBounce => {
                s = pulse(0.5, st.advance(240)) * @exp(-t * 60);
            },
            .laser => {
                const f: f32 = 220 + 1200 * @exp(-t * 16);
                s = pulse(0.4, st.advance(f)) * @exp(-t * 14);
            },
            .capsuleCatch => {
                const half = dur / 2;
                const seg: f32 = @floor(t / half) * half;
                const f: f32 = if (t < half) 660 else 990;
                s = pulse(0.5, st.advance(f)) * @exp(-(t - seg) * 18);
            },
            .ballLost => {
                const f: f32 = 80 + 420 * @exp(-t * 7);
                s = pulse(0.5, st.advance(f)) * @max(0, 1 - t / dur) * @exp(-t * 2);
            },
            .explosion => {
                lp += 0.3 * (st.n() - lp);
                s = lp * @exp(-t * 7) * 2 + pulse(0.5, st.advance(55)) * @exp(-t * 9) * 0.4;
            },
            .bossHit => {
                s = pulse(0.5, st.advance(130)) * @exp(-t * 22) * 0.9 + st.n() * @exp(-t * 45) * 0.4;
            },
            .levelClear => {
                const notes = [6]f32{ 523, 659, 784, 1047, 1319, 1568 };
                const segDur = dur / 6;
                const seg = @min(@as(usize, 5), @as(usize, @intFromFloat(t / segDur)));
                s = pulse(0.25, st.advance(notes[seg])) * @exp(-(t - @as(f32, @floatFromInt(seg)) * segDur) * 8);
            },
            .gameOver => {
                const notes = [4]f32{ 392, 330, 311, 262 };
                const segDur = dur / 4;
                const seg = @min(@as(usize, 3), @as(usize, @intFromFloat(t / segDur)));
                s = pulse(0.5, st.advance(notes[seg])) * @exp(-(t - @as(f32, @floatFromInt(seg)) * segDur) * 6);
            },
            .victory => {
                const notes = [6]f32{ 523, 659, 784, 1047, 784, 1047 };
                const segDur = dur / 6;
                const seg = @min(@as(usize, 5), @as(usize, @intFromFloat(t / segDur)));
                const f = notes[seg];
                const env = @exp(-(t - @as(f32, @floatFromInt(seg)) * segDur) * 5);
                s = (pulse(0.25, st.advance(f)) + 0.4 * pulse(0.125, st.advance(f * 2))) * env;
            },
            .menuMove => {
                // short UI blip: crisp high tick with a fast decay
                s = pulse(0.25, st.advance(1047)) * @exp(-t * 70);
            },
            .bossShot => {
                // heavier downward "pew", distinct from the player laser's zip
                const f: f32 = 520 - 340 * (t / dur);
                s = pulse(0.5, st.advance(f)) * @exp(-t * 22) * 0.9 + st.n() * @exp(-t * 55) * 0.2;
            },
        }
        buf[i] = @intFromFloat(math.clamp(s, -1, 1) * 26000);
    }
    return i;
}

// ---------------------------------------------------------------- primitives

/// Pulse wave: 1 while `phase` (in [0,1)) < duty, else -1.
pub fn pulse(duty: f32, phase: f32) f32 {
    return if (phase < duty) 1 else -1;
}

// ------------------------------------------------------------------ tests

const testing = std.testing;

test "pulse duty cycle produces the right ratio" {
    var highs: usize = 0;
    const n = 1000;
    for (0..n) |i| {
        if (pulse(0.25, @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n))) > 0) highs += 1;
    }
    try testing.expectApproxEqAbs(@as(f32, 250), @as(f32, @floatFromInt(highs)), 25);
}

test "every sfx generates non-silent in-range samples" {
    const kinds = .{
        SfxKind.brickHit, .steelClank,   .paddleBounce, .wallBounce,
        .laser,           .capsuleCatch, .ballLost,     .explosion,
        .bossHit,         .levelClear,   .gameOver,     .victory,
    };
    inline for (kinds) |kind| {
        const count = sfxSampleCount(kind);
        try testing.expect(count > 0);
        const buf = try testing.allocator.alloc(i16, count);
        defer testing.allocator.free(buf);
        const written = genSfx(kind, buf);
        try testing.expectEqual(count, written);
        var energy: i64 = 0;
        for (buf) |s| energy += @as(i64, s) * @as(i64, s);
        try testing.expect(energy > 0);
    }
}

//! Procedural audio DSP: SFX generation + the music pitch ramp. Music is
//! embedded CC0 tracks decoded by raylib (see audio.zig and
//! src/music/CREDITS.txt).
//! Pure Zig (no raylib) — audio.zig wires the output into raylib. See SPEC.md.

const std = @import("std");
const math = std.math;
const gmod = @import("game.zig");

pub const SampleRate: u32 = 22050;

pub const SfxKind = enum {
    brickHit,
    steelClank,
    bumperBounce,
    paddleBounce,
    wallBounce,
    laser,
    capsuleCatch,
    curse,
    ballLost,
    explosion,
    bossHit,
    levelClear,
    gameOver,
    menuMove,
    bossShot,
    /// Fireball pierce hit: a short whoosh as the ball flies through a brick.
    pierce,
    /// The boss phasing a hit through: an ethereal descending whoo.
    bossGhost,
    /// A charger winding up its dive: a rising, throbbing hum.
    bossTelegraph,
    /// A dive in flight: a sustained wind-rush, stopped when the dive ends.
    bossDive,
};

fn sfxDur(kind: SfxKind) f32 {
    return switch (kind) {
        .brickHit => 0.08,
        .steelClank => 0.10,
        .bumperBounce => 0.12,
        .paddleBounce => 0.06,
        .wallBounce => 0.05,
        .laser => 0.12,
        .capsuleCatch => 0.10,
        .curse => 0.10,
        .ballLost => 0.35,
        .explosion => 0.40,
        .bossHit => 0.15,
        .levelClear => 0.60,
        .gameOver => 0.70,
        .menuMove => 0.06,
        .bossShot => 0.14,
        .pierce => 0.12,
        .bossGhost => 0.30,
        .bossTelegraph => 0.35,
        .bossDive => 2.5,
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
            .bumperBounce => {
                // pinball "boing": an upward pitch bend with a fast decay
                const f: f32 = 300 + 900 * @exp(-t * 15);
                s = pulse(0.5, st.advance(f)) * @exp(-t * 15) * 0.9;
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
            .curse => {
                // descending counterpart of capsuleCatch: the bad news chime
                const half = dur / 2;
                const seg: f32 = @floor(t / half) * half;
                const f: f32 = if (t < half) 990 else 660;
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
            .menuMove => {
                // short UI blip: crisp high tick with a fast decay
                s = pulse(0.25, st.advance(1047)) * @exp(-t * 70);
            },
            .bossShot => {
                // heavier downward "pew", distinct from the player laser's zip
                const f: f32 = 520 - 340 * (t / dur);
                s = pulse(0.5, st.advance(f)) * @exp(-t * 22) * 0.9 + st.n() * @exp(-t * 55) * 0.2;
            },
            .pierce => {
                // fireball whoosh: a lowpassed noise burst with a fast
                // downward bend — distinct from the brickHit thunk
                lp += 0.5 * (st.n() - lp);
                const f: f32 = 900 - 500 * (t / dur);
                s = (lp * 0.8 + pulse(0.3, st.advance(f)) * 0.4) * @exp(-t * 25);
            },
            .bossGhost => {
                // A phantom pass-through: two soft detuned tones slide down
                // together under a slow swell and vibrato — airy and ghostly,
                // distinct from the pierce whoosh.
                const f: f32 = 660 - 340 * (t / dur);
                const vib: f32 = 1.0 + 0.03 * @sin(2 * math.pi * 7 * t);
                const swell: f32 = @min(1.0, t / 0.05) * @exp(-t * 5) * @min(1.0, (dur - t) / 0.04);
                s = (pulse(0.5, st.advance(f * vib)) + 0.7 * pulse(0.5, st.advance(f * vib * 1.01))) * 0.5 * swell;
            },
            .bossTelegraph => {
                // An ominous wind-up: a rising hum under a fast tremolo that
                // builds tension — "brace yourself, the dive is coming."
                const f: f32 = 140 + 260 * (t / dur);
                const throb: f32 = 0.55 + 0.45 * @sin(2 * math.pi * 18 * t);
                const env: f32 = @min(1.0, t / 0.02) * @min(1.0, (dur - t) / 0.04);
                s = pulse(0.5, st.advance(f)) * throb * env;
            },
            .bossDive => {
                // A sustained dive rush: a quick downward whoosh as the dive
                // launches, then a steady wind-rush for as long as the body
                // dives (the caller stops it at dive end). Noise-dominant so
                // the abrupt stop doesn't click.
                lp += 0.45 * (st.n() - lp);
                const whoosh: f32 = @exp(-t * 9);
                const f: f32 = 900 - 620 * @min(1.0, t / 0.25);
                s = (lp * 0.85 + pulse(0.3, st.advance(f)) * 0.25 * whoosh) * @min(1.0, t / 0.02);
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

// -------------------------------------------------------- music pitch ramp

/// Seconds for the music pitch to travel its full fireball range
/// (1.0 ↔ FireballMusicPitch). Activation and expiry both ease over this.
pub const PitchRampDuration: f32 = 0.3;

/// Pitch change per second that makes the full fireball swing take exactly
/// PitchRampDuration.
pub fn pitchRampRate() f32 {
    return (gmod.FireballMusicPitch - 1.0) / PitchRampDuration;
}

/// Pure easing step: moves `current` toward `target` by at most `rate * dt`,
/// landing exactly on the target. Symmetric — ramps up and down alike.
pub fn rampStep(current: f32, target: f32, dt: f32, rate: f32) f32 {
    const delta = target - current;
    const maxStep = rate * dt;
    if (@abs(delta) <= maxStep) return target;
    return current + if (delta > 0) maxStep else -maxStep;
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
        .laser,           .capsuleCatch, .curse,        .ballLost,
        .explosion,       .bossHit,      .levelClear,   .gameOver,
        .bumperBounce,    .pierce,       .bossGhost,    .bossTelegraph,
        .bossDive,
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

test "rampStep eases toward the target without overshooting" {
    // Moves by exactly rate * dt while far from the target...
    try testing.expectEqual(@as(f32, 1.1), rampStep(1.0, 1.2, 0.1, 1.0));
    // ...and lands exactly on it once within one step.
    try testing.expectEqual(@as(f32, 1.2), rampStep(1.15, 1.2, 0.1, 1.0));
    // A zero-dt frame holds still.
    try testing.expectEqual(@as(f32, 1.0), rampStep(1.0, 1.2, 0.0, 1.0));
    // Already at the target: no movement.
    try testing.expectEqual(@as(f32, 1.2), rampStep(1.2, 1.2, 0.1, 1.0));
}

test "rampStep is symmetric: it ramps down as well as up" {
    try testing.expectEqual(@as(f32, 1.1), rampStep(1.2, 1.0, 0.1, 1.0));
    try testing.expectEqual(@as(f32, 1.0), rampStep(1.05, 1.0, 0.1, 1.0));
}

test "the full fireball pitch swing takes about PitchRampDuration" {
    const rate = pitchRampRate();
    const dt: f32 = 1.0 / 60.0;
    var p: f32 = 1.0;
    var t: f32 = 0;
    while (p < gmod.FireballMusicPitch) : (t += dt) p = rampStep(p, gmod.FireballMusicPitch, dt, rate);
    // Frame quantization: the swing finishes within two frames of the target.
    try testing.expect(t > PitchRampDuration - 2 * dt);
    try testing.expect(t < PitchRampDuration + 2 * dt);
}

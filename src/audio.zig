//! raylib audio wiring: SFX bank from procedural waves + embedded music tracks.
//! All DSP lives in audio_synth.zig (pure); this module only talks to raylib.

const std = @import("std");
const rl = @import("raylib");
const synth = @import("audio_synth.zig");
const gmod = @import("game.zig");

const MaxSfxSamples: usize = 22050; // > 0.9s at 22050 Hz, covers every effect
const MusicVolume: f32 = 0.5; // music sits under the SFX

/// CC0 tracks by Juhani Junkala (see src/music/CREDITS.txt), embedded at
/// compile time so native and wasm behave identically with no runtime file I/O.
/// raylib decodes OGG from memory and loops it seamlessly (looping = true).
fn trackData(track: gmod.Track) []const u8 {
    return switch (track) {
        .title => @embedFile("music/title.ogg"),
        .level1 => @embedFile("music/level1.ogg"),
        .level2 => @embedFile("music/level2.ogg"),
        .level3 => @embedFile("music/level3.ogg"),
        .boss => @embedFile("music/boss.ogg"),
        .ending => @embedFile("music/ending.ogg"),
    };
}

pub const Audio = struct {
    sfx: [std.enums.values(synth.SfxKind).len]rl.Sound = undefined,
    music: rl.Music = undefined,
    track: gmod.Track = .title,
    musicOk: bool = false,
    paused: bool = false,

    pub fn init() Audio {
        var sfxBuf: [MaxSfxSamples]i16 = undefined;
        var sounds: [std.enums.values(synth.SfxKind).len]rl.Sound = undefined;
        inline for (std.enums.values(synth.SfxKind), 0..) |kind, i| {
            const count = synth.sfxSampleCount(kind);
            const written = synth.genSfx(kind, sfxBuf[0..count]);
            std.debug.assert(written == count);
            const wave = rl.Wave{
                .frameCount = @intCast(count),
                .sampleRate = synth.SampleRate,
                .sampleSize = 16,
                .channels = 1,
                .data = @ptrCast(sfxBuf[0..count].ptr),
            };
            sounds[i] = rl.loadSoundFromWave(wave);
        }
        var self = Audio{ .sfx = sounds };
        self.loadTrack(.title);
        return self;
    }

    fn loadTrack(self: *Audio, track: gmod.Track) void {
        if (self.musicOk) {
            rl.stopMusicStream(self.music);
            rl.unloadMusicStream(self.music);
            self.musicOk = false;
        }
        self.track = track;
        self.music = rl.loadMusicStreamFromMemory(".ogg", trackData(track)) catch |err| {
            std.debug.print("warn: could not load music track {s}: {s}\n", .{ @tagName(track), @errorName(err) });
            return;
        };
        rl.setMusicVolume(self.music, MusicVolume);
        rl.playMusicStream(self.music);
        self.musicOk = true;
        self.paused = false; // a freshly loaded track always starts unpaused
    }

    pub fn deinit(self: *Audio) void {
        for (self.sfx) |s| rl.unloadSound(s);
        if (self.musicOk) rl.unloadMusicStream(self.music);
    }

    pub fn playSfx(self: *const Audio, kind: synth.SfxKind) void {
        rl.playSound(self.sfx[@backingInt(kind)]);
    }

    pub fn setTrack(self: *Audio, track: gmod.Track) void {
        if (self.track != track) self.loadTrack(track);
    }

    /// Pause/resume the music stream (game pause). Idempotent: only acts on
    /// state changes, so it is safe to call every frame. While paused,
    /// update() keeps running — raylib's device callback skips paused
    /// buffers, so the stream simply stops being consumed.
    pub fn setPaused(self: *Audio, paused: bool) void {
        if (!self.musicOk or self.paused == paused) return;
        self.paused = paused;
        if (paused) rl.pauseMusicStream(self.music) else rl.resumeMusicStream(self.music);
    }

    /// Refill the music stream. raylib loops the track internally, so this only
    /// has to run every frame while music is loaded.
    pub fn update(self: *Audio) void {
        if (!self.musicOk) return;
        rl.updateMusicStream(self.music);
    }
};
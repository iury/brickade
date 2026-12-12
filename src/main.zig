//! BRICKADE — full-retro SNES-vibe Arkanoid clone.
//! Wires pure game logic (game.zig), rendering (render.zig) and audio (audio.zig).

const std = @import("std");
const builtin = @import("builtin");
const rl = @import("raylib");
const gmod = @import("game.zig");
const levels = @import("levels.zig");
const render = @import("render.zig");
const audio_mod = @import("audio.zig");
const synth = @import("audio_synth.zig");
const gamepad = @import("gamepad.zig");
const touchui = @import("touchui.zig");
const save_mod = @import("save.zig");

const isWasm = builtin.target.os.tag == .emscripten;

/// The dive rush fades to mute over this long when the dive ends instead of
/// cutting (see the diveFade state in the main loop).
const DiveFadeTime: f32 = 0.3;

/// Fullscreen interop, provided by web/fullscreen.js via emcc --js-library.
/// Only exists on wasm; every call site is comptime-gated on isWasm so
/// native builds never reference the symbol. bd_init arms the JS listeners
/// (orientation auto-fullscreen, wake-lock re-acquire) at startup.
extern fn bd_init() void;
extern fn bd_toggle_fullscreen() void;

/// Save interop (wasm only, same js-library): localStorage backed by the
/// "brickade-save" key. bd_save_load returns the stored JSON (or null);
/// the returned pointer is only valid until the next call into JS, so the
/// caller must consume it immediately.
extern fn bd_save_load() callconv(.c) ?[*:0]const u8;
extern fn bd_save_store(json: [*:0]const u8) void;

/// NUL-terminate a slice for a libc call (caller owns).
fn toC(alloc: std.mem.Allocator, s: []const u8) ![:0]u8 {
    const z = try alloc.allocSentinel(u8, s.len, 0);
    @memcpy(z[0..s.len], s);
    return z;
}

/// The native save directory: $XDG_DATA_HOME/brickade, falling back to
/// ~/.local/share/brickade (the XDG data dir). Caller owns the result.
fn nativeSaveDir(alloc: std.mem.Allocator) ![]u8 {
    if (std.c.getenv("XDG_DATA_HOME")) |d| {
        return std.fmt.allocPrint(alloc, "{s}/brickade", .{std.mem.span(d)});
    }
    const home = std.mem.span(std.c.getenv("HOME") orelse return error.NoHome);
    return std.fmt.allocPrint(alloc, "{s}/.local/share/brickade", .{home});
}

/// Load the save at startup: wasm reads localStorage, native reads
/// <xdg-data-dir>/brickade/save.json. Missing or corrupt data yields a
/// fresh default save (save.zig guarantees the corrupt-data half).
fn loadSave(alloc: std.mem.Allocator) save_mod.Save {
    if (comptime isWasm) {
        const json = bd_save_load() orelse return .{};
        return save_mod.parse(alloc, std.mem.span(json)) catch .{};
    }
    const dir = nativeSaveDir(alloc) catch return .{};
    defer alloc.free(dir);
    const path = std.fmt.allocPrintSentinel(alloc, "{s}/save.json", .{dir}, 0) catch return .{};
    defer alloc.free(path);
    const fd = std.c.open(path.ptr, .{}); // O_RDONLY
    if (fd < 0) return .{}; // no save yet: fresh defaults
    defer _ = std.c.close(fd);
    // Saves are tiny; one bounded buffer beats streaming plumbing.
    const maxSave: usize = 1 << 16;
    const text = alloc.alloc(u8, maxSave) catch return .{};
    defer alloc.free(text);
    var len: usize = 0;
    while (len < maxSave) {
        const n = std.c.read(fd, text[len..].ptr, maxSave - len);
        if (n <= 0) break;
        len += @intCast(n);
    }
    return save_mod.parse(alloc, text[0..len]) catch .{};
}

/// Persist the save: same split as loadSave. Best effort throughout — a
/// failed write (read-only fs, private-mode browser) must never break the
/// session.
fn persistSave(alloc: std.mem.Allocator, s: save_mod.Save) void {
    const json = save_mod.serialize(alloc, s) catch return;
    defer alloc.free(json);
    if (comptime isWasm) {
        const zjson = toC(alloc, json) catch return;
        defer alloc.free(zjson);
        bd_save_store(zjson);
        return;
    }
    const dir = nativeSaveDir(alloc) catch return;
    defer alloc.free(dir);
    // mkdir -p by hand: the XDG base itself may be missing too. EEXIST and
    // any other failure here is harmless — the open below gives the truth.
    if (std.fs.path.dirname(dir)) |parent| {
        const pz = toC(alloc, parent) catch return;
        defer alloc.free(pz);
        _ = std.c.mkdir(pz, @as(std.c.mode_t, 0o755));
    }
    const dz = toC(alloc, dir) catch return;
    defer alloc.free(dz);
    _ = std.c.mkdir(dz, @as(std.c.mode_t, 0o755));
    const path = std.fmt.allocPrintSentinel(alloc, "{s}/save.json", .{dir}, 0) catch return;
    defer alloc.free(path);
    // Write to a temp file and rename: rename is atomic, so a crash mid-
    // write leaves the previous save.json intact instead of a truncation.
    const tmp = std.fmt.allocPrintSentinel(alloc, "{s}/save.json.tmp", .{dir}, 0) catch return;
    defer alloc.free(tmp);
    const fd = std.c.open(
        tmp.ptr,
        .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true },
        @as(std.c.mode_t, 0o644),
    );
    if (fd < 0) return;
    defer _ = std.c.close(fd);
    var off: usize = 0;
    while (off < json.len) {
        const n = std.c.write(fd, json[off..].ptr, json.len - off);
        if (n <= 0) return; // interrupted or failed: best effort, give up
        off += @intCast(n);
    }
    _ = std.c.rename(tmp.ptr, path.ptr);
}

pub fn main() anyerror!void {
    rl.initWindow(800, 600, "BRICKADE");
    defer rl.closeWindow();
    gamepad.init();
    if (isWasm) bd_init(); // arm fullscreen/orientation/wake-lock JS listeners
    rl.setTargetFPS(60);
    rl.setExitKey(.null); // Esc is pause; quit via window close or title-screen Esc
    rl.initAudioDevice();

    const alloc = std.heap.page_allocator;

    var g = gmod.Game.init(@intCast(@as(u32, @intFromFloat(@trunc(rl.getTime() * 1000))) & 0xffff_ffff));
    g.loadSave(loadSave(alloc)); // medals + high score (fresh defaults when missing/corrupt)
    var rd = render.Renderer.init();
    var audio = audio_mod.Audio.init();
    defer audio.deinit();

    var events: [gmod.MaxEvents]gmod.Event = undefined;
    // The dive rush fades to mute when the dive ends: this counts the fade
    // down (null = not fading). See DiveFadeTime.
    var diveFade: ?f32 = null;

    // Demo mode (BRICKADE_DEMO=1): scripted input timeline + auto-screenshots.
    const demo = std.c.getenv("BRICKADE_DEMO") != null;
    var demoT: f32 = 0;
    var demoWarped = false;
    var shotDone = [_]bool{ false, false, false, false };
    const shotTimes = [_]f32{ 1.2, 3.5, 5.6, 8.5 };

    // Hysteresis state for analog stick navigation, per gamepad slot.
    var gpMenuX: [4]i8 = .{ 0, 0, 0, 0 };
    var gpMenuY: [4]i8 = .{ 0, 0, 0, 0 };

    // Touch state (mobile controls): the tracker resolves every touch point
    // against the current screen layout (touchui.zig) and turns the stream
    // into per-frame FrameInput. It holds all tap/hold bookkeeping itself.
    var touchTracker = touchui.Tracker{};

    while (!rl.windowShouldClose()) {
        const dt = @min(rl.getFrameTime(), 1.0 / 20.0);

        // ---------------------------------------------------------- input
        var input = gmod.Input{};
        if (rl.isKeyDown(.left) or rl.isKeyDown(.a)) input.moveDir = -1;
        if (rl.isKeyDown(.right) or rl.isKeyDown(.d)) input.moveDir = 1;
        if (rl.isKeyDown(.up) or rl.isKeyDown(.w)) input.moveY = -1;
        if (rl.isKeyDown(.down) or rl.isKeyDown(.s)) input.moveY = 1;
        if (rl.isKeyDown(.space) or rl.isKeyDown(.x) or rl.isKeyDown(.enter)) input.action = true;
        if (rl.isKeyPressed(.p) or rl.isKeyPressed(.escape)) input.pause = true;

        // Gamepads: merge every connected slot instead of stopping at the
        // first one — empty receiver/keyboard slots report no input, so they
        // can't shadow the real controller. Stick (hysteresis + dominant-axis
        // arbitration, see below) or d-pad for movement and menu navigation;
        // any face button = contextual action, Start = pause.
        for (0..4) |i| {
            const gp: c_int = @intCast(i);
            if (!rl.isGamepadAvailable(gp)) continue;
            // Analog stick with hysteresis (engage past 0.5, release back
            // past 0.2) so jitter or a light graze can't fire several steps
            // for one tap, plus dominant-axis arbitration: a diagonal push
            // moves one axis only, so a tilted stick can't change the
            // difficulty and toggle the menu row at the same time.
            const xaxis = rl.getGamepadAxisMovement(gp, .left_x);
            const yaxis = rl.getGamepadAxisMovement(gp, .left_y);
            // A pad that is silent on the wire (e.g. a Switch 2 Pro stuck in
            // Bluetooth mode) still enumerates with stale full-deflection
            // axes; skip slots whose sticks are pinned at the extremes so a
            // dead pad can't fight a live one for control.
            const rx = rl.getGamepadAxisMovement(gp, .right_x);
            const ry = rl.getGamepadAxisMovement(gp, .right_y);
            if (@abs(xaxis) == 1.0 and @abs(yaxis) == 1.0 and
                @abs(rx) == 1.0 and @abs(ry) == 1.0) continue;
            if (gpMenuX[i] == 0) {
                if (xaxis < -0.5) gpMenuX[i] = -1;
                if (xaxis > 0.5) gpMenuX[i] = 1;
            } else if ((gpMenuX[i] < 0 and xaxis > -0.2) or (gpMenuX[i] > 0 and xaxis < 0.2)) {
                gpMenuX[i] = 0;
            }
            if (gpMenuY[i] == 0) {
                if (yaxis < -0.5) gpMenuY[i] = -1;
                if (yaxis > 0.5) gpMenuY[i] = 1;
            } else if ((gpMenuY[i] < 0 and yaxis > -0.2) or (gpMenuY[i] > 0 and yaxis < 0.2)) {
                gpMenuY[i] = 0;
            }
            var mx = gpMenuX[i];
            var my = gpMenuY[i];
            if (mx != 0 and my != 0) {
                if (@abs(xaxis) >= @abs(yaxis)) my = 0 else mx = 0;
            }
            if (input.moveDir == 0) input.moveDir = @floatFromInt(mx);
            if (input.moveY == 0) input.moveY = @floatFromInt(my);
            if (rl.isGamepadButtonDown(gp, .left_face_left)) input.moveDir = -1;
            if (rl.isGamepadButtonDown(gp, .left_face_right)) input.moveDir = 1;
            if (rl.isGamepadButtonDown(gp, .left_face_up)) input.moveY = -1;
            if (rl.isGamepadButtonDown(gp, .left_face_down)) input.moveY = 1;
            if (rl.isGamepadButtonDown(gp, .right_face_up) or
                rl.isGamepadButtonDown(gp, .right_face_right) or
                rl.isGamepadButtonDown(gp, .right_face_down) or
                rl.isGamepadButtonDown(gp, .right_face_left)) input.action = true;
            if (rl.isGamepadButtonPressed(gp, .middle_right)) input.pause = true;
        }

        // Touch (mobile): hold-to-steer movement overlay plus tappable menus.
        // Every touch point is resolved against the current screen's layout
        // (touchui.zig is the single source of truth for all rects); the
        // tracker turns the stream into FrameInput, folded into the game
        // Input below. Multi-touch safe: one thumb can hold a movement tile
        // while another taps to launch.
        const nTouch = rl.getTouchPointCount();
        if (nTouch > 0) rd.touchActive = true;
        const screen: touchui.Screen = switch (g.phase) {
            .title => .title,
            .stageSelect => .stageSelect,
            .playing => .playing,
            .paused => .paused,
            .levelClear, .gameOver, .victory => .results,
        };
        var samples: [8]touchui.TouchSample = undefined; // MAX_TOUCH_POINTS
        for (0..@intCast(nTouch)) |i| {
            const idx: i32 = @intCast(i);
            const tp = rl.getTouchPosition(idx);
            samples[i] = .{
                .id = rl.getTouchPointId(idx),
                .world = render.screenToWorld(tp.x, tp.y, rl.getScreenWidth(), rl.getScreenHeight()),
            };
        }
        // Always feed the tracker — even with zero samples — so it sees every
        // release and deactivates its slots. Skipping empty frames would leave
        // a slot active, and a reused touch id would then look like the same
        // finger still held: the next tap would never register as a fresh
        // press (only the first tap of a session would fire).
        const fi = touchTracker.update(samples[0..@intCast(nTouch)], screen, rl.getTime());
        if (fi.moveDir != 0) input.moveDir = fi.moveDir;
        rd.touchMoveLeft = fi.moveLeftHeld;
        rd.touchMoveRight = fi.moveRightHeld;
        if (fi.action) input.action = true;
        if (fi.pause) input.pause = true;
        if (fi.fullscreen and isWasm) bd_toggle_fullscreen();
        input.selectDifficulty = fi.selectDifficulty;
        input.openStageMenu = fi.openStageMenu;
        input.selectStage = fi.selectStage;
        input.stageBack = fi.stageBack;
        input.startPressed = fi.startPressed;
        input.pickPause = fi.pickPause;

        // Esc on the title quits the game — but only on desktop. On web there
        // is no window to close, so breaking the loop would just leave a black
        // canvas; there it's a no-op.
        if (g.phase == .title and !isWasm and rl.isKeyPressed(.escape)) break;

        if (demo) {
            demoT += dt;
            input = .{};
            if (demoT > 0.5 and demoT < 0.7) input.action = true; // start game
            if (demoT > 2.0 and demoT < 2.2) input.action = true; // launch ball
            if (demoT > 2.5 and demoT < 4.5) input.moveDir = 1; // paddle right
            if (demoT > 5.0 and demoT < 5.2) input.pause = true; // pause
            if (demoT > 5.8 and demoT < 6.0) input.pause = true; // resume
            if (demoT > 6.5 and !demoWarped) {
                demoWarped = true;
                g.startLevel(3); // boss level
            }
            if (demoT > 7.5 and demoT < 7.7) input.action = true; // launch at boss
            for (shotTimes, 0..) |s, i| {
                if (demoT >= s and !shotDone[i]) {
                    shotDone[i] = true;
                    var pathBuf: [64]u8 = undefined;
                    const path = std.mem.printSentinel(&pathBuf, "/tmp/opencode/auto_{d}.png", .{i}, 0) catch continue;
                    rl.takeScreenshot(path);
                }
            }
        }

        // ---------------------------------------------------------- update
        g.update(dt, input);
        // Persist immediately when the game changed the save (medal earned,
        // high score banked): one write per change, never per frame.
        if (g.saveDirty) {
            g.saveDirty = false;
            persistSave(alloc, g.save);
        }
        const n = g.drainEvents(&events);
        const evs = events[0..n];

        for (evs) |ev| {
            // The dive is the one sustained sound: it plays on .bossDive and
            // fades to mute on .bossDiveEnd (the dive was caught or ran out).
            // Every other event maps to a one-shot SFX below.
            if (ev == .bossDive) {
                audio.setSfxVolume(.bossDive, 1.0); // a fresh dive starts loud
                diveFade = null;
            }
            if (ev == .bossDiveEnd) diveFade = DiveFadeTime;
            const sfx: ?synth.SfxKind = switch (ev) {
                .brickDestroyed => |k| switch (k) {
                    .steel => .steelClank,
                    .explosive => .explosion,
                    else => .brickHit,
                },
                .brickCracked => .brickHit,
                .steelBounce => .steelClank,
                .fireballPierce => .pierce,
                .fireballReady => .capsuleCatch, // the reward chime: a free fireball
                .bumperBounce => .bumperBounce,
                .wallBounce => .wallBounce,
                .paddleBounce, .launched => .paddleBounce,
                .capsuleDropped => null,
                .capsuleCaught => |p| switch (p) {
                    .inverted, .overdrive, .paddleShrink, .chaos => .curse,
                    else => .capsuleCatch,
                },
                .laserFire => .laser,
                .ballLost => .ballLost,
                .gameOver => .gameOver,
                .bossHit => .bossHit,
                .bossPhase, .bossDefeat => .explosion,
                // The boss kill rings the level-clear jingle — every fight
                // ends the same way, over the ending theme.
                .victory => .levelClear,
                .menuMove => .menuMove,
                .bossShot => .bossShot,
                .paddleHit => .steelClank,
                // M5 boss mechanics: dedicated voices for the telegraph hum
                // and the ghost pass-through, a sustained rush for the dive,
                // and an explosion for the split.
                .bossCharge => .bossTelegraph,
                .bossGhost => .bossGhost,
                .bossDive => .bossDive,
                .bossDiveEnd => null, // faded above
                .miniDefeat => .explosion,
                .bossSplit => .explosion,
                // Boss levels ring the clear jingle at the kill (the .victory
                // event); the clear event would double it, so it stays silent.
                .levelClear => if (levels.bossFight(g.levelIndex) != null) null else .levelClear,
            };
            if (sfx) |s| audio.playSfx(s);
        }

        // The dive rush fades to mute instead of cutting when the dive ends.
        if (diveFade) |*fd| {
            fd.* -= dt;
            if (fd.* <= 0) {
                audio.stopSfx(.bossDive);
                diveFade = null;
            } else {
                audio.setSfxVolume(.bossDive, fd.* / DiveFadeTime);
            }
        }

        // Pausing the game pauses the bg music.
        audio.setPaused(g.phase == .paused);
        // The boss theme stays on through the splitter fight: the split
        // flips boss.active off while the minis keep fighting.
        audio.setTrack(gmod.trackFor(g.phase, g.levelIndex, g.boss.active or g.miniCount > 0));
        // Fireball raises the pitch, but only while actually playing: the
        // timer freezes outside .playing, so gate it or the ending/title
        // music would stay pitch-shifted after a fireball kill or quit.
        // The shift eases in and out over synth.PitchRampDuration.
        audio.setPitch(if (g.phase == .playing) gmod.musicPitchFor(g.fireballTimer) else 1.0, dt);
        audio.update();
        rd.update(dt, &g, evs);

        // ---------------------------------------------------------- draw
        rl.beginDrawing();
        defer rl.endDrawing();
        rd.draw(&g);
    }
}

//! BRICKADE — full-retro SNES-vibe Arkanoid clone.
//! Wires pure game logic (game.zig), rendering (render.zig) and audio (audio.zig).

const std = @import("std");
const builtin = @import("builtin");
const rl = @import("raylib");
const gmod = @import("game.zig");
const render = @import("render.zig");
const audio_mod = @import("audio.zig");
const synth = @import("audio_synth.zig");
const gamepad = @import("gamepad.zig");

const isWasm = builtin.target.os.tag == .emscripten;

/// Fullscreen interop, provided by web/fullscreen.js via emcc --js-library.
/// Only exists on wasm; every call site is comptime-gated on isWasm so
/// native builds never reference the symbol. bd_init arms the JS listeners
/// (orientation auto-fullscreen, wake-lock re-acquire) at startup.
extern fn bd_init() void;
extern fn bd_toggle_fullscreen() void;

/// True when world point `w` lies inside rect `r`.
fn inRect(w: gmod.Vec2, r: rl.Rectangle) bool {
    return w.x >= r.x and w.x <= r.x + r.width and
        w.y >= r.y and w.y <= r.y + r.height;
}

/// True when world point `w` lies inside `r` grown by `pad` on every side.
fn inRectPadded(w: gmod.Vec2, r: rl.Rectangle, pad: f32) bool {
    return w.x >= r.x - pad and w.x <= r.x + r.width + pad and
        w.y >= r.y - pad and w.y <= r.y + r.height + pad;
}

pub fn main() anyerror!void {
    rl.initWindow(800, 600, "BRICKADE");
    defer rl.closeWindow();
    gamepad.init();
    if (isWasm) bd_init(); // arm fullscreen/orientation/wake-lock JS listeners
    rl.setTargetFPS(60);
    rl.setExitKey(.null); // Esc is pause; quit via window close or title-screen Esc
    rl.initAudioDevice();

    var g = gmod.Game.init(@intCast(@as(u32, @intFromFloat(@trunc(rl.getTime() * 1000))) & 0xffff_ffff));
    var rd = render.Renderer.init();
    var audio = audio_mod.Audio.init();
    defer audio.deinit();

    var events: [gmod.MaxEvents]gmod.Event = undefined;

    // Demo mode (BRICKADE_DEMO=1): scripted input timeline + auto-screenshots.
    const demo = std.c.getenv("BRICKADE_DEMO") != null;
    var demoT: f32 = 0;
    var demoWarped = false;
    var shotDone = [_]bool{ false, false, false, false };
    const shotTimes = [_]f32{ 1.2, 3.5, 5.6, 8.5 };

    // Hysteresis state for analog stick navigation, per gamepad slot.
    var gpMenuX: [4]i8 = .{ 0, 0, 0, 0 };
    var gpMenuY: [4]i8 = .{ 0, 0, 0, 0 };

    // Touch state (mobile controls): drag steers, tap acts, swipe navigates.
    var touchDown = false;
    var touchIsPause = false;
    var touchIsFullscreen = false;
    var touchInStrip = false; // near-miss on a drawn button: consume, don't act
    var touchStartT: f64 = 0;
    var touchStartX: f32 = 0;
    var touchStartY: f32 = 0;
    var lastTouchX: f32 = 0;
    var lastTouchY: f32 = 0;
    var swipeAnchorX: f32 = 0;
    var swipeAnchorY: f32 = 0;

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

        // Touch (mobile): drag anywhere to steer the paddle, tap for the
        // contextual action, swipe for menu navigation. Only the first touch
        // point is used; extra fingers are ignored. The on-screen pause
        // button takes priority over drag/tap when the press starts on it.
        const nTouch = rl.getTouchPointCount();
        if (nTouch > 0) {
            rd.touchActive = true;
            const tx: f32 = @floatFromInt(rl.getTouchX());
            const ty: f32 = @floatFromInt(rl.getTouchY());
            if (!touchDown) {
                touchDown = true;
                touchStartT = rl.getTime();
                touchStartX = tx;
                touchStartY = ty;
                swipeAnchorX = tx;
                swipeAnchorY = ty;
                touchIsPause = false;
                touchIsFullscreen = false;
                touchInStrip = false;
                const w = render.screenToWorld(tx, ty, rl.getScreenWidth(), rl.getScreenHeight());
                // The pause button is only drawn while playing/paused, so only
                // hit-test it there — on other screens that corner must stay
                // available for the tap-to-confirm action.
                const r = render.PauseButtonRect;
                const pauseDrawn = g.phase == .playing or g.phase == .paused;
                touchIsPause = pauseDrawn and inRect(w, r);
                if (touchIsPause) input.pause = true;
                // The fullscreen button is only drawn on non-playing screens,
                // so only hit-test it there — during play that corner must
                // stay available for paddle steering / the launch tap.
                const fsDrawn = isWasm and g.phase != .playing;
                if (fsDrawn) {
                    const fr = render.FullscreenButtonRect;
                    touchIsFullscreen = inRect(w, fr);
                    if (touchIsFullscreen) {
                        // requestFullscreen needs user activation; the touch
                        // that just landed on the button still counts.
                        bd_toggle_fullscreen();
                    }
                }
                // Safety net: a press that starts on the drawn button strip —
                // even a few pixels off the glyph — is consumed here, so it
                // can never fall through to the contextual action (e.g. an
                // unpause when the fullscreen button is missed). Dragging is
                // left alone: only the release tap is gated.
                const pad: f32 = 12;
                if (pauseDrawn and inRectPadded(w, r, pad)) touchInStrip = true;
                if (fsDrawn and inRectPadded(w, render.FullscreenButtonRect, pad)) touchInStrip = true;
            }
            lastTouchX = tx;
            lastTouchY = ty;
            if (!touchIsPause and !touchIsFullscreen) {
                if (g.phase == .playing) {
                    // Drag: the paddle chases the finger's world X.
                    const w = render.screenToWorld(tx, ty, rl.getScreenWidth(), rl.getScreenHeight());
                    input.touchTargetX = w.x;
                } else {
                    // Menus: every 40px of swipe travel fires one navigation
                    // edge; the anchor resets so a long drag steps repeatedly.
                    const dx = tx - swipeAnchorX;
                    const dy = ty - swipeAnchorY;
                    if (@abs(dy) >= @abs(dx)) {
                        if (dy > 40) {
                            input.moveY = 1;
                            swipeAnchorY = ty;
                        } else if (dy < -40) {
                            input.moveY = -1;
                            swipeAnchorY = ty;
                        }
                    } else {
                        if (dx > 40) {
                            input.moveDir = 1;
                            swipeAnchorX = tx;
                        } else if (dx < -40) {
                            input.moveDir = -1;
                            swipeAnchorX = tx;
                        }
                    }
                }
            }
        } else if (touchDown) {
            touchDown = false;
            if (!touchIsPause and !touchIsFullscreen and !touchInStrip) {
                // Tap: a quick release with almost no travel = the action.
                const elapsed = rl.getTime() - touchStartT;
                const dx = lastTouchX - touchStartX;
                const dy = lastTouchY - touchStartY;
                const thresh: f32 = 25; // screen px; generous for high-DPI thumbs
                if (elapsed < 0.35 and dx * dx + dy * dy < thresh * thresh) {
                    input.action = true;
                }
            }
        }

        if (g.phase == .title and rl.isKeyPressed(.escape)) break;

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
                g.startLevel(4); // boss level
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
        const n = g.drainEvents(&events);
        const evs = events[0..n];

        for (evs) |ev| {
            const sfx: ?synth.SfxKind = switch (ev) {
                .brickDestroyed => |k| switch (k) {
                    .steel => .steelClank,
                    .explosive => .explosion,
                    else => .brickHit,
                },
                .brickCracked => .brickHit,
                .steelBounce => .steelClank,
                .wallBounce => .wallBounce,
                .paddleBounce, .launched => .paddleBounce,
                .capsuleDropped => null,
                .capsuleCaught => .capsuleCatch,
                .laserFire => .laser,
                .ballLost => .ballLost,
                .gameOver => .gameOver,
                .levelClear => .levelClear,
                .bossHit => .bossHit,
                .bossPhase, .bossDefeat => .explosion,
                .victory => .victory,
                .menuMove => .menuMove,
                .bossShot => .bossShot,
                .paddleHit => .steelClank,
            };
            if (sfx) |s| audio.playSfx(s);
        }

        audio.setPaused(g.phase == .paused); // pausing the game pauses the bg music
        audio.setTrack(gmod.trackFor(g.phase, g.levelIndex, g.boss.active));
        audio.update();
        rd.update(dt, &g, evs);

        // ---------------------------------------------------------- draw
        rl.beginDrawing();
        defer rl.endDrawing();
        rd.draw(&g);
    }
}

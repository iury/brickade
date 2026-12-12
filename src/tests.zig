//! Test root: imports every pure (raylib-free) module so `zig build test`
//! collects all `test` blocks in the logic layer. TDD: see SPEC.md.

test {
    _ = @import("physics.zig");
    _ = @import("levels.zig");
    _ = @import("save.zig");
    _ = @import("game.zig");
    _ = @import("audio_synth.zig");
    _ = @import("touchui.zig");
}

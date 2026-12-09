//! Gamepad setup shared by the game and the diagnostic probe.

const rl = @import("raylib");

// GLFW matches mappings with a plain strcmp on the full GUID, which includes
// the firmware version. Its bundled DB pins the Xbox Series controller to
// version 0x0501 and knows nothing about the Switch 2 Pro (057e:2069), so
// newer firmware / newer pads get no mapping and glfwGetGamepadState() fails,
// making the pad read as completely dead. Entries below (SDL_GameControllerDB
// format, Linux) cover both; the GUID is bustype/vendor/product/version
// little-endian, which is what GLFW computes on Linux. No-op on web (mappings
// are a GLFW-only concept).
const extra_mappings =
    \\030000007e0500006920000011010000,Nintendo Switch 2 Pro Controller,a:b0,b:b1,back:b14,dpdown:b8,dpleft:b10,dpright:b9,dpup:b11,guide:b16,leftshoulder:b12,leftstick:b15,lefttrigger:b13,leftx:a0,lefty:a1~,misc1:b17,misc2:b20,paddle1:b18,paddle2:b19,rightshoulder:b4,rightstick:b7,righttrigger:b5,rightx:a2,righty:a3~,start:b6,x:b2,y:b3,platform:Linux,
    \\030000005e040000120b000017050000,Microsoft Xbox Series S|X Controller,a:b0,b:b1,back:b6,dpdown:h0.4,dpleft:h0.8,dpright:h0.2,dpup:h0.1,guide:b8,leftshoulder:b4,leftstick:b9,lefttrigger:a2,leftx:a0,lefty:a1,rightshoulder:b5,rightstick:b10,righttrigger:a5,rightx:a3,righty:a4,start:b7,x:b2,y:b3,platform:Linux
;

/// Call once after window creation, before polling gamepads.
pub fn init() void {
    _ = rl.setGamepadMappings(extra_mappings);
}
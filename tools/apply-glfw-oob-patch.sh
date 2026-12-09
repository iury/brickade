#!/bin/sh
# Re-applies the bounds-check fix for GLFW issue #2922 to the cached raylib
# source. The cache (zig-pkg/) is gitignored, so the patch is lost whenever
# the cache is wiped (e.g. `zig clean`, new machine). Run this after any
# fresh `zig build` fetch if the game crashes with:
#   panic: index -199 out of bounds for type 'int[512]'
#
# Root cause: a keyboard exposing an EV_ABS axis gets opened as a joystick by
# raylib; its EV_KEY events then hit handleKeyEvent() in linux_joystick.c,
# which indexes keyMap[code - BTN_MISC] without a bounds check.
set -eu

file=$(find "$(dirname "$0")/../zig-pkg" -path '*glfw/src/linux_joystick.c' -print -quit 2>/dev/null)

if [ -z "$file" ]; then
    echo "error: zig-pkg cache not found; run 'zig build' first" >&2
    exit 1
fi

if grep -q 'code < BTN_MISC || code >= KEY_CNT' "$file"; then
    echo "patch already applied: $file"
    exit 0
fi

python3 - "$file" <<'EOF'
import sys
path = sys.argv[1]
src = open(path).read()
old = """static void handleKeyEvent(_GLFWjoystick* js, int code, int value)
{
"""
new = """static void handleKeyEvent(_GLFWjoystick* js, int code, int value)
{
    // LOCAL PATCH (glfw/glfw#2922): a device opened as a joystick (e.g. a
    // keyboard that reports an EV_ABS axis) can deliver EV_KEY events whose
    // code is outside the range mapped in keyMap, producing a negative index.
    // Ignore such events instead of reading out of bounds.
    if (code < BTN_MISC || code >= KEY_CNT)
        return;
"""
if old not in src:
    sys.exit("error: unexpected handleKeyEvent signature; patch manually: " + path)
open(path, 'w').write(src.replace(old, new, 1))
print("patch applied: " + path)
EOF

echo "done; run 'zig build' to pick it up"
// BRICKADE mobile interop — linked into the wasm build via emcc
// --js-library (see build.zig). Two jobs: the in-game fullscreen button
// (all platform behaviour lives here) and the save-data shim (the M6
// persistence backend: one JSON string in localStorage).
//
// One button, platform-appropriate behaviour:
//   - Native Fullscreen API available (Android Chrome, iPadOS, desktop):
//     request/exit fullscreen on the canvas, lock the screen to landscape
//     (best effort — Android only), and hold a screen wake lock.
//   - No native fullscreen (iPhone Safari): CSS pseudo-fullscreen. Inside
//     the site embed we postMessage the parent page, which stretches the
//     iframe to the viewport; standalone we stretch the shell document
//     directly. The game letterboxes itself (raylib fitZoom), so this is
//     purely an immersion win — no rotation forcing (iOS can't lock).
//   - Android: physically rotating to landscape also auto-enters native
//     fullscreen (best effort; the button stays as the fallback).
//
// Canvas fitting: whenever the canvas element's box and its drawing buffer
// disagree in aspect ratio (object-fit: contain letterboxes the picture —
// Chromium's UA stylesheet in native fullscreen, the site's injected CSS in
// the embed, the shell in pseudo-fullscreen), raylib's touch normalization
// maps taps linearly across the element box and misses the drawn glyphs.
// The fitter below shrinks the element itself to the letterboxed picture
// and centres it in its parent, so element box == drawn content == the box
// raylib maps. Native fullscreen therefore targets the parent wrapper: the
// UA forces a fullscreened canvas to 100% x 100% even against inline
// !important styles, but a fullscreened wrapper leaves the canvas free.
//
// The button is only ever drawn on touch devices on non-playing screens,
// so nothing here needs to know about game phases.
//
// EMSCRIPTEN JS-LIBRARY NOTES (emcc tree-shakes js-libraries):
//   - Only symbols merged into LibraryManager.library are emitted. Plain
//     top-level functions/vars are dropped, so every helper below is a
//     library symbol. `$`-prefixed symbols are JS-only (not exported to
//     wasm) and are emitted with the `$` stripped.
//   - Helpers are pulled in via `__deps` decorators; the jsifier follows
//     them transitively. Do NOT remove a `__deps` entry without checking
//     the helper is still reachable from an exported entry point.
//   - The file is evaluated in Node at build time: no top-level DOM access.

mergeInto(LibraryManager.library, {
    // Shared state. Emitted as `var __bd = {...};` in the JS library block.
    $__bd: {
        active: false, // native OR pseudo fullscreen is on
        nativeActive: false, // native Fullscreen API is on
        pseudoActive: false, // CSS pseudo-fullscreen is on
        wakeLock: null,
        initialized: false,
    },

    // ------------------------------------------------------------ wasm API

    bd_init: function () {
        __bdInit();
    },
    bd_init__deps: ['$__bdInit'],

    bd_toggle_fullscreen: function () {
        __bdInit();
        __bdToggle();
    },
    bd_toggle_fullscreen__deps: ['$__bdInit', '$__bdToggle'],

    // ------------------------------------------------------------ save
    // Persistence shim (plan M6): the whole save file as one JSON string
    // under the "brickade-save" key. Private-mode browsers throw on
    // access; swallow it and let the game run on fresh defaults.

    bd_save_load: function () {
        try {
            return window.localStorage.getItem('brickade-save');
        } catch (e) {
            return null;
        }
    },

    bd_save_store: function (ptr) {
        try {
            window.localStorage.setItem('brickade-save', UTF8ToString(ptr));
        } catch (e) {}
    },
    bd_save_store__deps: ['$UTF8ToString'],

    // ------------------------------------------------------------ helpers

    $__bdCanvas: function () {
        if (typeof Module !== 'undefined' && Module && Module.canvas) return Module.canvas;
        return document.querySelector('canvas');
    },

    $__bdNativeSupported: function () {
        var d = document;
        return !!(d.fullscreenEnabled || d.webkitFullscreenEnabled);
    },

    $__bdIsLandscape: function () {
        try {
            if (window.screen && screen.orientation && typeof screen.orientation.type === 'string') {
                return screen.orientation.type.indexOf('landscape') === 0;
            }
        } catch (e) {}
        return window.innerWidth > window.innerHeight;
    },

    $__bdSync: function () {
        __bd.active = __bd.nativeActive || __bd.pseudoActive;
    },
    $__bdSync__deps: ['$__bd'],

    // ------------------------------------------------------------ canvas fit

    // Shrink the canvas element to the contain-fit box of its parent and
    // centre it there, so the element box matches the drawn picture and
    // raylib's linear touch mapping lands on the drawn glyphs. No-op while
    // the element box already matches the buffer aspect (windowed layouts).
    $__bdFitCanvas: function () {
        var c = __bdCanvas();
        if (!c || !c.parentElement) return;
        var host = c.parentElement;
        var bufW = c.width, bufH = c.height;
        if (bufW <= 0 || bufH <= 0) return;
        var aw = host.clientWidth, ah = host.clientHeight;
        if (aw <= 0 || ah <= 0) {
            aw = window.innerWidth;
            ah = window.innerHeight;
        }
        if (aw <= 0 || ah <= 0) return;
        var bufAr = bufW / bufH;
        var doFit = !!c.__bdFitted; // once fitted, recompute on every resize
        if (!doFit) {
            var r = c.getBoundingClientRect();
            var boxAr = r.width / r.height;
            var mismatch = Math.abs(bufAr - boxAr) > 0.01 * bufAr;
            var overflow = r.height > ah + 2 || r.width > aw + 2;
            doFit = mismatch || overflow;
        }
        if (!doFit) return;
        var w = aw, h = w / bufAr;
        if (h > ah) {
            h = ah;
            w = h * bufAr;
        }
        if (c.__bdFitted && Math.abs(w - aw) < 1 && Math.abs(h - ah) < 1) {
            // Container is back to the buffer aspect: drop the inline sizes.
            __bdUnfitCanvas();
            return;
        }
        if (host.__bdHostStyled !== true) {
            host.__bdHostStyled = true;
            host.style.display = 'flex';
            host.style.alignItems = 'center';
            host.style.justifyContent = 'center';
        }
        // Inline !important: the site embed injects `width/height: 100%
        // !important` on the canvas, and only an inline !important beats a
        // stylesheet !important.
        c.style.setProperty('width', w + 'px', 'important');
        c.style.setProperty('height', h + 'px', 'important');
        c.__bdFitted = true;
    },
    $__bdFitCanvas__deps: ['$__bdCanvas', '$__bdUnfitCanvas'],

    $__bdUnfitCanvas: function () {
        var c = __bdCanvas();
        if (!c) return;
        c.__bdFitted = false;
        c.style.removeProperty('width');
        c.style.removeProperty('height');
        var host = c.parentElement;
        if (host && host.__bdHostStyled === true) {
            host.__bdHostStyled = false;
            host.style.display = '';
            host.style.alignItems = '';
            host.style.justifyContent = '';
        }
    },
    $__bdUnfitCanvas__deps: ['$__bdCanvas'],

    // The element to hand to requestFullscreen(): the canvas' parent
    // wrapper, so the canvas inside stays CSS-sizeable (see header note).
    $__bdFullscreenTarget: function () {
        var c = __bdCanvas();
        if (c && c.parentElement) return c.parentElement;
        return c;
    },
    $__bdFullscreenTarget__deps: ['$__bdCanvas'],

    // ------------------------------------------------------------ wake lock

    $__bdAcquireWakeLock: function () {
        if (!navigator.wakeLock || __bd.wakeLock) return;
        navigator.wakeLock
            .request('screen')
            .then(function (l) {
                __bd.wakeLock = l;
                if (l && l.addEventListener) {
                    l.addEventListener('release', function () {
                        __bd.wakeLock = null;
                    });
                }
            })
            .catch(function () {});
    },
    $__bdAcquireWakeLock__deps: ['$__bd'],

    $__bdReleaseWakeLock: function () {
        if (!__bd.wakeLock) return;
        var l = __bd.wakeLock;
        __bd.wakeLock = null;
        try {
            l.release();
        } catch (e) {}
    },
    $__bdReleaseWakeLock__deps: ['$__bd'],

    // ------------------------------------------------------------ orientation

    $__bdLockOrientation: function () {
        try {
            if (screen.orientation && screen.orientation.lock) {
                var p = screen.orientation.lock('landscape');
                if (p && p.catch) p.catch(function () {});
            }
        } catch (e) {}
    },

    $__bdUnlockOrientation: function () {
        try {
            if (screen.orientation && screen.orientation.unlock) screen.orientation.unlock();
        } catch (e) {}
    },

    // ------------------------------------------------------------ native

    $__bdEnterNative: function () {
        var el = __bdFullscreenTarget();
        var req = el && (el.requestFullscreen || el.webkitRequestFullscreen);
        if (!req) {
            __bdEnterPseudo();
            return;
        }
        var p = req.call(el);
        // If the request is rejected (e.g. iframe without allow="fullscreen"),
        // fall back to the CSS trick so the button still does something.
        if (p && p.catch) p.catch(function () { __bdEnterPseudo(); });
        __bdLockOrientation();
    },
    $__bdEnterNative__deps: ['$__bdFullscreenTarget', '$__bdEnterPseudo', '$__bdLockOrientation'],

    $__bdExitNative: function () {
        var ex = document.exitFullscreen || document.webkitExitFullscreen;
        if (ex) {
            var p = ex.call(document);
            if (p && p.catch) p.catch(function () {});
        }
        __bdUnlockOrientation();
    },
    $__bdExitNative__deps: ['$__bdUnlockOrientation'],

    // ------------------------------------------------------------ pseudo (CSS)

    $__bdEnterPseudo: function () {
        __bd.pseudoActive = true;
        __bdSync();
        if (window.self !== window.top) {
            // Site embed: ask the parent page to stretch the iframe.
            try {
                window.parent.postMessage({ type: 'brickade-fullscreen', active: true }, '*');
            } catch (e) {}
        } else {
            // Standalone: stretch the shell document directly.
            document.body.classList.add('bd-pseudo-fullscreen');
        }
        __bdFitCanvas();
    },
    $__bdEnterPseudo__deps: ['$__bd', '$__bdSync', '$__bdFitCanvas'],

    $__bdExitPseudo: function () {
        __bd.pseudoActive = false;
        __bdSync();
        if (window.self !== window.top) {
            try {
                window.parent.postMessage({ type: 'brickade-fullscreen', active: false }, '*');
            } catch (e) {}
        } else {
            document.body.classList.remove('bd-pseudo-fullscreen');
        }
        __bdUnfitCanvas();
    },
    $__bdExitPseudo__deps: ['$__bd', '$__bdSync', '$__bdUnfitCanvas'],

    // ------------------------------------------------------------ toggle

    $__bdEnter: function () {
        __bdAcquireWakeLock();
        if (__bdNativeSupported()) __bdEnterNative();
        else __bdEnterPseudo();
    },
    $__bdEnter__deps: ['$__bdAcquireWakeLock', '$__bdNativeSupported', '$__bdEnterNative', '$__bdEnterPseudo'],

    $__bdExit: function () {
        if (__bd.nativeActive) __bdExitNative();
        else if (__bd.pseudoActive) __bdExitPseudo();
        __bdReleaseWakeLock();
        __bdSync();
    },
    $__bdExit__deps: ['$__bd', '$__bdExitNative', '$__bdExitPseudo', '$__bdReleaseWakeLock', '$__bdSync'],

    $__bdToggle: function () {
        if (__bd.active) __bdExit();
        else __bdEnter();
    },
    $__bdToggle__deps: ['$__bd', '$__bdEnter', '$__bdExit'],

    // ------------------------------------------------------------ init

    $__bdInit: function () {
        if (__bd.initialized) return;
        __bd.initialized = true;

        // Track native fullscreen state (back gesture, Esc, etc.).
        var onChange = function () {
            __bd.nativeActive = !!(document.fullscreenElement || document.webkitFullscreenElement);
            __bdSync();
            if (!__bd.active) __bdReleaseWakeLock();
            if (__bd.nativeActive) {
                __bdFitCanvas();
                // Layout may not have settled when fullscreenchange fires.
                if (window.requestAnimationFrame) {
                    window.requestAnimationFrame(function () { __bdFitCanvas(); });
                }
            } else if (!__bd.pseudoActive) {
                __bdUnfitCanvas();
            }
        };
        document.addEventListener('fullscreenchange', onChange);
        document.addEventListener('webkitfullscreenchange', onChange);

        // Re-fit whenever the available box changes: window resize, device
        // rotation, the site stretching/unstretching the embed iframe, or
        // the tab becoming visible again (mobile URL bar collapse).
        var onReflow = function () {
            if (__bd.active || document.fullscreenElement || document.webkitFullscreenElement) {
                __bdFitCanvas();
            }
        };
        window.addEventListener('resize', onReflow);
        window.addEventListener('orientationchange', onReflow);
        document.addEventListener('visibilitychange', function () {
            if (document.visibilityState === 'visible') {
                onReflow();
                // Re-acquire the wake lock when the page becomes visible again
                // (browsers drop it when the tab is backgrounded).
                if (__bd.active) __bdAcquireWakeLock();
            }
        });

        // Android: rotating to landscape auto-enters native fullscreen. Best
        // effort — the orientation-change handler may lack user activation on
        // some builds; a rejection just leaves the button as the fallback.
        var onOrient = function () {
            setTimeout(function () {
                if (__bdNativeSupported() && !__bd.active && __bdIsLandscape()) __bdEnterNative();
            }, 150);
        };
        try {
            if (window.screen && screen.orientation && screen.orientation.addEventListener) {
                screen.orientation.addEventListener('change', onOrient);
            }
        } catch (e) {}
        window.addEventListener('orientationchange', onOrient);

        // Initial fit: the page can load already letterboxed (embed in a
        // non-4:3 frame), and layout settles a tick after boot.
        __bdFitCanvas();
        setTimeout(function () { __bdFitCanvas(); }, 300);
    },
    $__bdInit__deps: ['$__bd', '$__bdNativeSupported', '$__bdIsLandscape', '$__bdEnterNative', '$__bdSync', '$__bdReleaseWakeLock', '$__bdAcquireWakeLock', '$__bdFitCanvas', '$__bdUnfitCanvas'],
});
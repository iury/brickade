import { useEffect, useRef, useState } from "react";
import { BRICK_COLORS } from "../content.js";

// Hides raylib's shell chrome (gray header, log textarea) inside the
// same-origin iframe and letterboxes the game canvas to the frame.
// touch-action:none keeps finger drags inside the game instead of
// scrolling the page or triggering pull-to-refresh.
const SHELL_CSS = `
  html, body { height: 100%; overflow: hidden; background: #0d0a1a; }
  #header, #output { display: none !important; }
  .emscripten_border { border: 0; height: 100%; }
  canvas.emscripten {
    display: block;
    width: 100% !important;
    height: 100% !important;
    object-fit: contain;
    touch-action: none;
    -webkit-tap-highlight-color: transparent;
    user-select: none;
  }
`;

// Hero: title treatment + click-to-load the wasm game in an iframe.
// On phones a note about the touch controls shows under the play button.
export default function Hero() {
  const [loaded, setLoaded] = useState(false);
  const [ready, setReady] = useState(false);
  const [pseudoFullscreen, setPseudoFullscreen] = useState(false);
  const frameRef = useRef(null);

  // The game's in-game fullscreen button postMessages us when it wants the
  // CSS pseudo-fullscreen (iPhone / no native Fullscreen API): stretch the
  // iframe to fill the viewport. The game letterboxes itself, so this fills
  // the screen with the centered 4:3 picture.
  useEffect(() => {
    const onMsg = (e) => {
      if (e.data && e.data.type === "brickade-fullscreen") {
        setPseudoFullscreen(!!e.data.active);
      }
    };
    window.addEventListener("message", onMsg);
    return () => window.removeEventListener("message", onMsg);
  }, []);

  // Keyboard focus has to live inside the iframe, otherwise Space scrolls
  // this page instead of launching the ball. The frame is same-origin, so
  // we can simply hand focus to its canvas.
  const focusGame = () => {
    const win = frameRef.current?.contentWindow;
    const doc = frameRef.current?.contentDocument;
    if (!win || !doc) return;
    win.focus();
    doc.getElementById("canvas")?.focus();
  };

  const handleLoad = () => {
    const doc = frameRef.current?.contentDocument;
    const win = frameRef.current?.contentWindow;
    if (!doc || !win) {
      setReady(true);
      return;
    }
    const style = doc.createElement("style");
    style.textContent = SHELL_CSS;
    doc.head.appendChild(style);
    focusGame();

    // Ready = emscripten booted the runtime and the main loop is running.
    // Polling that flag beats watching the shell's #status text, which some
    // browsers never advance past "Downloading..." (e.g. when the shell's
    // external CDN script fails and window.onerror overwrites it).
    const isDone = () => win.Module?.calledRun === true;
    const markReady = () => {
      focusGame();
      setReady(true);
    };
    if (isDone()) {
      markReady();
      return;
    }
    let fallback = 0;
    const timer = setInterval(() => {
      if (isDone()) {
        clearInterval(timer);
        clearTimeout(fallback);
        markReady();
      }
    }, 150);
    fallback = setTimeout(() => {
      clearInterval(timer);
      markReady();
    }, 15000);
  };

  return (
    <header className="hero" id="play">
      <div className="brick-row" aria-hidden="true">
        {BRICK_COLORS.map((color) => (
          <span key={color} className="deco-brick" style={{ "--c": color }} />
        ))}
      </div>

      <h1 className="hero-title">BRICKADE</h1>
      <p className="hero-tag">
        A full-retro breakout. Sixteen stages, twelve power-ups — every pixel drawn
        in code.
      </p>

      {loaded ? (
        <div className={"game-frame" + (pseudoFullscreen ? " bd-pseudo-fullscreen" : "")}>
          {!ready && <div className="game-loading">LOADING…</div>}
          <iframe
            ref={frameRef}
            src="/game/brickade.html"
            title="BRICKADE — playable in browser"
            allow="autoplay; fullscreen"
            onLoad={handleLoad}
          />
        </div>
      ) : (
        <>
          <button className="play-btn" onClick={() => setLoaded(true)}>
            PLAY NOW
          </button>
          <p className="play-hint">Runs in your browser — no install, no download.</p>
          <p className="mobile-note">
            Touch controls: hold ◀ ▶ to steer, tap anywhere (off the buttons)
            to launch. Menus are tap-driven.
          </p>
        </>
      )}

      {!loaded && (
        <div className="hero-art-bottom" aria-hidden="true">
          <div className="paddle-deco">
            <span className="ball-deco" />
          </div>
        </div>
      )}
    </header>
  );
}
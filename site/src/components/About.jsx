import Section from "./Section.jsx";

export default function About() {
  return (
    <Section
      id="about"
      eyebrow="06 · under the hood"
      title="About This Game"
      accent="#ff6ad0"
    >
      <div className="about-copy">
        <p>
          <strong>
            Developed by{" "}
            <a href="https://github.com/iury" rel="noreferrer">
              iury
            </a>{" "}
            and Qwen4.
          </strong>{" "}
          BRICKADE is a full-retro breakout
          written in <strong>Zig</strong> on top of <strong>raylib</strong>,
          shipping as a native desktop binary and as a WebAssembly build that
          runs in this very page.
        </p>
        <p>
          There is not a single sprite or image file in the game. Every brick,
          glow, particle and gradient is drawn procedurally each frame in the
          spirit of a 16-bit console, and every sound effect is synthesized at
          runtime from pure DSP. The only embedded media are six CC0 chiptune
          tracks.
        </p>
        <p>
          It targets the SNES era rather than the arcade original: vivid
          saturated palette, rounded tiles, soft glows — no pixel crunch.
        </p>
      </div>
      <div className="tech-chips">
        <span>Zig 0.17</span>
        <span>raylib 6.2</span>
        <span>WebAssembly / emscripten</span>
        <span>procedural rendering</span>
        <span>procedural audio</span>
      </div>
    </Section>
  );
}
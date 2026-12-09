import Section from "./Section.jsx";
import { CONTROLS } from "../content.js";

function KeyRow({ keys, alt, action }) {
  return (
    <div className="kbd-row">
      {keys.map((k) => (
        <kbd key={k}>{k}</kbd>
      ))}
      {alt && (
        <>
          <span className="kbd-alt">or</span>
          {alt.map((k) => (
            <kbd key={k}>{k}</kbd>
          ))}
        </>
      )}
      <span className="kbd-action">{action}</span>
    </div>
  );
}

export default function Controls() {
  return (
    <Section
      id="controls"
      eyebrow="01 · cockpit"
      title="Controls"
      accent="#5aff8a"
      lede="Keyboard, gamepad or touch — all three work, and the game adapts its prompts to whichever you use."
    >
      <div className="card-grid">
        <article className="card" style={{ "--accent": "#5aff8a" }}>
          <h3>Keyboard</h3>
          {CONTROLS.keyboard.map((row) => (
            <KeyRow key={row.action} {...row} />
          ))}
        </article>
        <article className="card" style={{ "--accent": "#c06aff" }}>
          <h3>Gamepad</h3>
          {CONTROLS.gamepad.map((row) => (
            <KeyRow key={row.action} {...row} />
          ))}
        </article>
        <article className="card" style={{ "--accent": "#3ec6ff" }}>
          <h3>Touch</h3>
          {CONTROLS.touch.map((row) => (
            <KeyRow key={row.action} {...row} />
          ))}
        </article>
      </div>
    </Section>
  );
}
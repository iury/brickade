import Section from "./Section.jsx";
import { POWERUPS, POWERUP_RULES } from "../content.js";

export default function PowerUps() {
  return (
    <Section
      id="power-ups"
      eyebrow="03 · arsenal"
      title="Power-Ups"
      accent="#ffd028"
      lede="Six capsules fall from the bricks. Catch one with the paddle and it changes the run — for better or, in the boss's case, for worse."
    >
      <div className="card-grid">
        {POWERUPS.map((pu) => (
          <article key={pu.id} className="card" style={{ "--accent": pu.color }}>
            <span className="capsule">{pu.letter}</span>
            <h3>{pu.name}</h3>
            <p>{pu.effect}</p>
            <span className="chip accent">{pu.duration}</span>
            {pu.note && <span className="chip">{pu.note}</span>}
          </article>
        ))}
      </div>
      <ul className="rules">
        {POWERUP_RULES.map((rule) => (
          <li key={rule}>{rule}</li>
        ))}
      </ul>
    </Section>
  );
}
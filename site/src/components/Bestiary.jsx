import Section from "./Section.jsx";
import { BRICKS } from "../content.js";

export default function Bestiary() {
  return (
    <Section
      id="bestiary"
      eyebrow="04 · field guide"
      title="Brick Bestiary"
      accent="#ff7020"
      lede="Seven kinds of brick stand between you and the boss. Some crack, some slide, some blow — one always pays out, and one always bounces back."
    >
      <div className="card-grid">
        {BRICKS.map((brick) => (
          <article key={brick.id} className="card" style={{ "--accent": brick.color }}>
            <span className={`brick-tile ${brick.variant ?? ""}`} />
            <h3>{brick.name}</h3>
            <p>{brick.behavior}</p>
            <span className="chip accent">
              {brick.points > 0 ? `${brick.points} pts` : "no points"}
            </span>
          </article>
        ))}
      </div>
    </Section>
  );
}
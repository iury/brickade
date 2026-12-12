import Section from "./Section.jsx";

const STEPS = [
  <>
    <strong>Launch and keep it alive.</strong> Press Space to launch the ball.
    If it touches the floor you lose a life — Easy starts with 5, Hard with a
    single one.
  </>,
  <>
    <strong>Break every brick.</strong> Clear all sixteen stages to win. Four
    bosses wait at stages 4, 8, 12 and 16 — each fight stacks a new trick on
    the last, and every boss gets angrier below half health.
  </>,
  <>
    <strong>Catch the capsules.</strong> Destroyed bricks sometimes drop a
    power-up pill. Steer the paddle into it before it falls past.
  </>,
  <>
    <strong>Chain your hits.</strong> Every brick broken without touching the
    paddle raises your combo — up to 8×. One paddle catch and it resets.
  </>,
  <>
    <strong>Beat the clock.</strong> Clear a stage under its par time and the
    leftover seconds pay out as bonus points.
  </>,
];

export default function HowToPlay() {
  return (
    <Section
      id="how-to-play"
      eyebrow="02 · briefing"
      title="How to Play"
      accent="#3ec6ff"
      lede="Break out of a room made of bricks. That is the whole game. Here is everything that matters."
    >
      <ol className="steps">
        {STEPS.map((step, i) => (
          <li key={i}>{step}</li>
        ))}
      </ol>
    </Section>
  );
}
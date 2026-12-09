import Section from "./Section.jsx";
import { TRACKS } from "../content.js";

export default function Credits() {
  return (
    <Section
      id="music"
      eyebrow="05 · soundtrack"
      title="Music Credits"
      accent="#c06aff"
      lede="Six chiptune tracks carry the game from title screen to victory. All sound effects, by contrast, are synthesized from scratch while you play."
    >
      <div className="card" style={{ "--accent": "#c06aff" }}>
        <p style={{ marginBottom: 16 }}>
          All music by <strong style={{ color: "var(--text)" }}>Juhani Junkala</strong>{" "}
          (SubspaceAudio), released under{" "}
          <a href="https://creativecommons.org/publicdomain/zero/1.0/">
            CC0 1.0 Universal
          </a>{" "}
          — public domain. No attribution required; credit appreciated.
        </p>
        {TRACKS.map((track) => (
          <div className="track-row" key={track.file}>
            <span className="track-file">{track.file}</span>
            <span className="track-use">{track.use}</span>
            <span className="track-pack">
              {track.pack} —{" "}
              <a href={track.url} rel="noreferrer">
                opengameart.org
              </a>
            </span>
          </div>
        ))}
      </div>
    </Section>
  );
}
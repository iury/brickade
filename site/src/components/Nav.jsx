import { useEffect, useState } from "react";

const LINKS = [
  ["play", "Play"],
  ["controls", "Controls"],
  ["how-to-play", "How to Play"],
  ["power-ups", "Power-Ups"],
  ["bestiary", "Bestiary"],
  ["music", "Music"],
  ["about", "About"],
];

export default function Nav() {
  const [active, setActive] = useState("play");

  useEffect(() => {
    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          if (entry.isIntersecting) setActive(entry.target.id);
        }
      },
      { rootMargin: "-40% 0px -55% 0px" },
    );
    for (const [id] of LINKS) {
      const el = document.getElementById(id);
      if (el) observer.observe(el);
    }
    return () => observer.disconnect();
  }, []);

  return (
    <nav className="nav">
      <a className="nav-logo" href="#play">
        BRICKADE
      </a>
      <div className="nav-links">
        {LINKS.map(([id, label]) => (
          <a key={id} href={`#${id}`} className={active === id ? "active" : ""}>
            {label}
          </a>
        ))}
      </div>
    </nav>
  );
}
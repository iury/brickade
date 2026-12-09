import { useEffect } from "react";
import Starfield from "./components/Starfield.jsx";
import Nav from "./components/Nav.jsx";
import Hero from "./components/Hero.jsx";
import HowToPlay from "./components/HowToPlay.jsx";
import PowerUps from "./components/PowerUps.jsx";
import Controls from "./components/Controls.jsx";
import Bestiary from "./components/Bestiary.jsx";
import Credits from "./components/Credits.jsx";
import About from "./components/About.jsx";
import Footer from "./components/Footer.jsx";

export default function App() {
  // Fade sections in as they enter the viewport.
  useEffect(() => {
    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          if (entry.isIntersecting) {
            entry.target.classList.add("visible");
            observer.unobserve(entry.target);
          }
        }
      },
      { threshold: 0.1 },
    );
    document.querySelectorAll(".reveal").forEach((el) => observer.observe(el));
    return () => observer.disconnect();
  }, []);

  return (
    <div className="app">
      <Starfield />
      <Nav />
      <main>
        <Hero />
        <Controls />
        <HowToPlay />
        <PowerUps />
        <Bestiary />
        <Credits />
        <About />
      </main>
      <Footer />
    </div>
  );
}
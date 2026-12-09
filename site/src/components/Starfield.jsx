import { useEffect, useRef } from "react";

// Drifting, twinkling starfield on a fixed canvas behind the page.
export default function Starfield() {
  const ref = useRef(null);

  useEffect(() => {
    const canvas = ref.current;
    const ctx = canvas.getContext("2d");
    const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    let stars = [];
    let raf = 0;

    const resize = () => {
      canvas.width = window.innerWidth * dpr;
      canvas.height = window.innerHeight * dpr;
      const count = Math.round((window.innerWidth * window.innerHeight) / 9000);
      stars = Array.from({ length: count }, () => ({
        x: Math.random() * canvas.width,
        y: Math.random() * canvas.height,
        r: (Math.random() * 1.1 + 0.4) * dpr,
        s: Math.random() * 0.22 + 0.04,
        p: Math.random() * Math.PI * 2,
      }));
      if (reduced) draw(0);
    };

    const draw = (t) => {
      ctx.clearRect(0, 0, canvas.width, canvas.height);
      ctx.fillStyle = "#8f9bd4";
      for (const st of stars) {
        const twinkle = 0.55 + 0.45 * Math.sin(t / 900 + st.p);
        ctx.globalAlpha = 0.2 + 0.55 * twinkle;
        ctx.beginPath();
        ctx.arc(st.x, st.y, st.r, 0, Math.PI * 2);
        ctx.fill();
      }
      ctx.globalAlpha = 1;
    };

    const tick = (t) => {
      for (const st of stars) {
        st.y += st.s * dpr;
        if (st.y > canvas.height + 2) {
          st.y = -2;
          st.x = Math.random() * canvas.width;
        }
      }
      draw(t);
      raf = requestAnimationFrame(tick);
    };

    resize();
    window.addEventListener("resize", resize);
    if (!reduced) raf = requestAnimationFrame(tick);

    return () => {
      cancelAnimationFrame(raf);
      window.removeEventListener("resize", resize);
    };
  }, []);

  return <canvas ref={ref} className="starfield" aria-hidden="true" />;
}
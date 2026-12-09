export default function Section({ id, eyebrow, title, accent, lede, children }) {
  return (
    <section id={id} className="section reveal" style={{ "--accent": accent }}>
      <p className="eyebrow">{eyebrow}</p>
      <h2>{title}</h2>
      {lede && <p className="section-lede">{lede}</p>}
      <div className="section-body">{children}</div>
    </section>
  );
}
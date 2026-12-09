// All site content is sourced from SPEC.md and src/ (game.zig, render.zig, levels.zig).

export const BRICK_COLORS = [
  "#ff4747",
  "#ff9440",
  "#ffd028",
  "#4ce05c",
  "#3ec6ff",
  "#5a7fff",
  "#c06aff",
  "#ff6ad0",
];

export const POWERUPS = [
  {
    id: "expand",
    letter: "E",
    color: "#3ec6ff",
    name: "Expand",
    effect: "Paddle grows to 160 px wide and cancels the boss-shot shrink or stun.",
    duration: "10 s",
    note: null,
  },
  {
    id: "slow",
    letter: "S",
    color: "#5a7fff",
    name: "Slow",
    effect: "Ball moves at 60% speed.",
    duration: "10 s",
    note: null,
  },
  {
    id: "laser",
    letter: "L",
    color: "#ff5a5a",
    name: "Laser",
    effect: "Autofire: a shot every 0.4 s, no button needed. Releases any held ball.",
    duration: "10 s",
    note: "Cancels Sticky",
  },
  {
    id: "sticky",
    letter: "B",
    color: "#5aff8a",
    name: "Sticky",
    effect: "One ball catches on the paddle, then releases automatically.",
    duration: "15 s",
    note: "Cancels Laser",
  },
  {
    id: "multiball",
    letter: "M",
    color: "#ffd028",
    name: "Multiball",
    effect: "Splits into 3 balls (max 6 alive), always moving upward.",
    duration: "instant",
    note: null,
  },
  {
    id: "life",
    letter: "+",
    color: "#ff6ad0",
    name: "Extra Life",
    effect: "One more life. Instantly.",
    duration: "instant",
    note: null,
  },
];

export const POWERUP_RULES = [
  "Capsules drop from destroyed bricks and boss hits — chance per difficulty: Easy 30%, Normal 20%, Hard 10%.",
  "Laser and Sticky are mutually exclusive: picking one up cancels the other, and picking up Laser releases any held ball.",
  "Re-collecting a timed power-up refreshes its timer (10 s, or 15 s for Sticky); effects never stack.",
  "Only one ball can be held at a time. Every release fires the ball in the last paddle movement direction.",
];

export const BRICKS = [
  {
    id: "standard",
    name: "Standard",
    color: "#4ce05c",
    points: 50,
    behavior: "Gone in one hit. The rainbow rows you came for.",
    variant: null,
  },
  {
    id: "tough",
    name: "Tough",
    color: "#28e0c8",
    points: 100,
    behavior: "Survives the first hit, cracks, then breaks on the second.",
    variant: "crack",
  },
  {
    id: "steel",
    name: "Steel",
    color: "#9aa0b4",
    points: 25,
    behavior: "Indestructible. The ball bounces; plan around it.",
    variant: "steel",
  },
  {
    id: "explosive",
    name: "Explosive",
    color: "#ff7020",
    points: 150,
    behavior: "Blasts all 8 neighbours — and chains into the next one.",
    variant: "explosive",
  },
];

export const CONTROLS = {
  keyboard: [
    { keys: ["←", "→"], alt: ["A", "D"], action: "Move the paddle" },
    { keys: ["↑", "↓"], alt: ["W", "S"], action: "Navigate menus" },
    { keys: ["Space"], alt: ["X", "Enter"], action: "Launch ball / confirm" },
    { keys: ["P"], alt: ["Esc"], action: "Pause" },
  ],
  gamepad: [
    { keys: ["Left stick", "D-pad"], alt: null, action: "Move the paddle" },
    { keys: ["Any face button"], alt: null, action: "Launch / confirm" },
    { keys: ["Start"], alt: null, action: "Pause" },
  ],
  touch: [
    { keys: ["Drag"], alt: null, action: "Steer the paddle" },
    { keys: ["Tap"], alt: null, action: "Launch / confirm" },
    { keys: ["Swipe"], alt: null, action: "Navigate menus" },
    { keys: ["⏸"], alt: null, action: "Pause (on-screen button)" },
    { keys: ["⛶"], alt: null, action: "Fullscreen (on-screen button)" },
  ],
};

export const TRACKS = [
  {
    file: "title.ogg",
    use: "Title screen",
    pack: "5 Chiptunes (Action) — a.k.a. Retro Game Music Pack",
    url: "https://opengameart.org/content/5-chiptunes-action",
  },
  {
    file: "level1–3.ogg",
    use: "Brick stages",
    pack: "5 Chiptunes (Action) — a.k.a. Retro Game Music Pack",
    url: "https://opengameart.org/content/5-chiptunes-action",
  },
  {
    file: "boss.ogg",
    use: "Boss fight",
    pack: "4 Chiptunes (Adventure), track “3. Boss Fight”",
    url: "https://opengameart.org/content/4-chiptunes-adventure",
  },
  {
    file: "ending.ogg",
    use: "Victory / game over",
    pack: "5 Chiptunes (Action) — a.k.a. Retro Game Music Pack",
    url: "https://opengameart.org/content/5-chiptunes-action",
  },
];
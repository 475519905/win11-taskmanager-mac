// Fluent-style 16px line icons (hand-drawn SVG; Segoe Fluent Icons is not redistributable).
const SK = 'fill="none" stroke="currentColor" stroke-width="1" stroke-linecap="round" stroke-linejoin="round"';
const ICONS = {
  menu: `<path ${SK} d="M2 4h12M2 8h12M2 12h12"/>`,
  search: `<circle ${SK} cx="9.5" cy="6.5" r="4"/><path ${SK} d="M6.6 9.4 2 14"/>`,
  capMin: `<path fill="none" stroke="currentColor" stroke-width="1" d="M3 8.5h10"/>`,
  capMax: `<rect fill="none" stroke="currentColor" stroke-width="1" x="3.5" y="3.5" width="9" height="9" rx="1.5"/>`,
  capRestore: `<rect fill="none" stroke="currentColor" stroke-width="1" x="3.5" y="5.5" width="7" height="7" rx="1.2"/><path fill="none" stroke="currentColor" stroke-width="1" d="M5.5 3.5h5.3c1 0 1.7.7 1.7 1.7v5.3"/>`,
  capClose: `<path fill="none" stroke="currentColor" stroke-width="1" d="M3.5 3.5l9 9M12.5 3.5l-9 9"/>`,
  processes: `<rect ${SK} x="2.5" y="2.5" width="4.5" height="4.5" rx="1"/><rect ${SK} x="9" y="2.5" width="4.5" height="4.5" rx="1"/><rect ${SK} x="2.5" y="9" width="4.5" height="4.5" rx="1"/><rect ${SK} x="9" y="9" width="4.5" height="4.5" rx="1"/>`,
  performance: `<rect ${SK} x="1.5" y="2.5" width="13" height="11" rx="2"/><path ${SK} d="M3.5 9h2l1.5-3 2 5 1.5-3h2"/>`,
  history: `<path ${SK} d="M2.5 8a5.5 5.5 0 1 0 1.6-3.9"/><path ${SK} d="M2.5 2.5v2.3h2.3"/><path ${SK} d="M8 5v3.2l2 1.3"/>`,
  startup: `<path ${SK} d="M2.6 11.5a5.6 5.6 0 1 1 10.8 0"/><path ${SK} d="M8 9.6 10.6 6"/><circle ${SK} cx="8" cy="10" r=".9"/><path ${SK} d="M2.5 13.5h11"/>`,
  users: `<circle ${SK} cx="6" cy="5.2" r="2.4"/><path ${SK} d="M1.8 13.5c0-2.4 1.9-4 4.2-4s4.2 1.6 4.2 4"/><circle ${SK} cx="11.3" cy="5.8" r="1.9"/><path ${SK} d="M11.4 9.6c1.7.1 2.9 1.5 2.9 3.4"/>`,
  details: `<path ${SK} d="M6 4h8M6 8h8M6 12h8"/><circle cx="3" cy="4" r=".9" fill="currentColor"/><circle cx="3" cy="8" r=".9" fill="currentColor"/><circle cx="3" cy="12" r=".9" fill="currentColor"/>`,
  services: `<path ${SK} d="M8 1.8 13.5 4.8v6.4L8 14.2 2.5 11.2V4.8z"/><path ${SK} d="M2.7 4.9 8 7.9l5.3-3M8 7.9v6.1"/>`,
  settings: `<circle ${SK} cx="8" cy="8" r="2"/><path ${SK} d="M6.9 1.6h2.2l.4 1.8 1.2.7 1.8-.6 1.1 1.9-1.4 1.3v1.4l1.4 1.3-1.1 1.9-1.8-.6-1.2.7-.4 1.8H6.9l-.4-1.8-1.2-.7-1.8.6-1.1-1.9 1.4-1.3V7.3L2.4 6l1.1-1.9 1.8.6 1.2-.7z"/>`,
  runTask: `<rect ${SK} x="1.5" y="3.5" width="10" height="10" rx="1.5"/><path ${SK} d="M4.5 1.5h8.5c.8 0 1.5.7 1.5 1.5v8.5M6.5 6.5v4M4.5 8.5h4"/>`,
  endTask: `<circle ${SK} cx="8" cy="8" r="5.8"/><path ${SK} d="M3.9 3.9l8.2 8.2"/>`,
  leaf: `<path ${SK} d="M3 13c0-6 3.5-9.5 10.5-10-.3 6.8-3.6 10.4-9 10.4"/><path ${SK} d="M3 13c2-3 4.2-5 7-6.5"/>`,
  view: `<rect ${SK} x="2" y="2.5" width="12" height="11" rx="1.5"/><path ${SK} d="M2 6h12M6 6v7.5"/>`,
  more: `<circle cx="3" cy="8" r="1" fill="currentColor"/><circle cx="8" cy="8" r="1" fill="currentColor"/><circle cx="13" cy="8" r="1" fill="currentColor"/>`,
  chevronDown: `<path ${SK} d="M4 6l4 4 4-4"/>`,
  chevronRight: `<path ${SK} d="M6 4l4 4-4 4"/>`,
  chevronUp: `<path ${SK} d="M4 10l4-4 4 4"/>`,
  sortUp: `<path ${SK} d="M5 9.5l3-3 3 3"/>`,
  sortDown: `<path ${SK} d="M5 6.5l3 3 3-3"/>`,
  play: `<path ${SK} d="M5 3.5v9l7-4.5z"/>`,
  stop: `<rect ${SK} x="4" y="4" width="8" height="8" rx="1"/>`,
  restart: `<path ${SK} d="M13 8a5 5 0 1 1-1.5-3.6"/><path ${SK} d="M12 1.8v2.8H9.2"/>`,
  check: `<path ${SK} d="M3.5 8.5l3 3 6-6.5"/>`,
  enable: `<circle ${SK} cx="8" cy="8" r="5.8"/><path ${SK} d="M5.4 8.2l1.8 1.8 3.4-3.6"/>`,
  folder: `<path ${SK} d="M1.5 4.5c0-.6.4-1 1-1h3.3l1.4 1.5h6.3c.6 0 1 .4 1 1v6.5c0 .6-.4 1-1 1H2.5c-.6 0-1-.4-1-1z"/>`,
  globe: `<circle ${SK} cx="8" cy="8" r="6"/><path ${SK} d="M2 8h12M8 2c-2.2 2.4-2.2 9.6 0 12M8 2c2.2 2.4 2.2 9.6 0 12"/>`,
  switchTo: `<rect ${SK} x="1.5" y="3" width="13" height="10" rx="1.5"/><path ${SK} d="M6.5 10.5 10 7M7.5 7H10v2.5"/>`,
  info: `<circle ${SK} cx="8" cy="8" r="6"/><path ${SK} d="M8 7.2v4"/><circle cx="8" cy="5" r=".7" fill="currentColor"/>`,
  feedback: `<path ${SK} d="M2.5 3.5h11v7h-6l-3 2.5v-2.5h-2z"/>`,
  exe: `<rect ${SK} x="2" y="2.5" width="12" height="11" rx="1.5"/><path ${SK} d="M2 5.5h12"/><circle cx="3.8" cy="4" r=".5" fill="currentColor"/><circle cx="5.3" cy="4" r=".5" fill="currentColor"/>`,
  user1: `<circle ${SK} cx="8" cy="5.5" r="2.8"/><path ${SK} d="M3 14c0-2.8 2.2-4.8 5-4.8s5 2 5 4.8"/>`,
  gear2: `<circle ${SK} cx="8" cy="8" r="5.5"/><circle ${SK} cx="8" cy="8" r="2"/>`,
};

function icon(name, cls = '') {
  return `<svg class="svgi ${cls}" viewBox="0 0 16 16" width="16" height="16" aria-hidden="true">${ICONS[name] || ''}</svg>`;
}

// App icon (original artwork, Fluent-ish).
const APP_ICON = `<svg viewBox="0 0 32 32" width="16" height="16"><defs><linearGradient id="tmg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#3ccbf4"/><stop offset="1" stop-color="#0f6cbd"/></linearGradient></defs><rect x="2" y="4" width="28" height="24" rx="5" fill="url(#tmg)"/><rect x="2" y="4" width="28" height="24" rx="5" fill="none" stroke="#0b4f8a" stroke-opacity=".35"/><path d="M6 18h5l2.5-6 4 10 3-7h5.5" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/></svg>`;

function hydrateIcons(root = document) {
  root.querySelectorAll('[data-icon]').forEach(el => { el.innerHTML = icon(el.dataset.icon); });
}

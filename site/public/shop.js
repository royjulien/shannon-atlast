// The invented candle shop. Every copy of it on the page shows the same state, so a change you ask for in
// the first demo is still there on the five devices further down.
const CANDLES = [
  ['Fig & Cedar', 28, '#1f5f4a', '#8fc7ae', '#e9f2e4', 120, '#cfe6d6'],
  ['Salt Orchard', 32, '#2c4a86', '#9db5e6', '#eef2fb', 100, '#d5dff6'],
  ['Plum Smoke', 30, '#7a2d56', '#d99cbd', '#f8e6ee', 130, '#f1d3e1'],
  ['Clementine', 26, '#c9531c', '#f2b48e', '#fff0e0', 92, '#fbdcc3'],
  ['Wet Stone', 34, '#39424a', '#a9b4bc', '#eef1f2', 112, '#d9dfe2'],
  ['Honey Reed', 28, '#a9760f', '#ecc977', '#fff6da', 124, '#f9e6b0'],
];

const candle = ([, , label, shadow, wax, h]) => {
  const y = 170 - h;
  return `<svg viewBox="0 0 160 190" aria-hidden="true"><ellipse cx="80" cy="174" rx="52" ry="8" fill="${shadow}" opacity=".35"/>
  <g class="flame"><path d="M80 ${y - 38}c10 13 9 24 0 27-9-3-10-14 0-27z" fill="#ffb43a"/><path d="M80 ${y - 27}c5 7 4 13 0 15-4-2-5-8 0-15z" fill="#fff3c9"/></g>
  <path d="M80 ${y - 12}v14" stroke="#3a2a20" stroke-width="3" stroke-linecap="round"/><rect x="40" y="${y}" width="80" height="${h}" rx="10" fill="${wax}"/>
  <ellipse cx="80" cy="${y + 4}" rx="40" ry="8" fill="#fff" opacity=".45"/><rect x="40" y="${y + h * 0.4}" width="80" height="${h * 0.36}" fill="${label}"/>
  <rect x="54" y="${y + h * 0.5}" width="52" height="4" rx="2" fill="#fff" opacity=".9"/><rect x="62" y="${y + h * 0.5 + 10}" width="36" height="3" rx="1.5" fill="#fff" opacity=".6"/></svg>`;
};

const FRESH = { button: '#23201c', ink: '#ffffff', dark: false, sale: 0, headline: 'Slow light for long evenings', big: false, bag: 2 };
export const shop = { ...FRESH };
const copies = new Set();

export function setShop(change) {
  Object.assign(shop, change);
  copies.forEach(paint);
}
/** Copies inside something that's going away stop being updated. */
export const forget = (root) => copies.forEach((c) => { if (root.contains(c)) copies.delete(c); });
export const resetShop = () => setShop({ ...FRESH });

function paint(el) {
  el.style.setProperty('--btn', shop.button);
  el.style.setProperty('--btn-ink', shop.ink);
  el.classList.toggle('dark', shop.dark);
  el.classList.toggle('big', shop.big);
  el.classList.toggle('sale', shop.sale > 0);
  el.querySelector('h3').textContent = shop.headline;
  el.querySelector('.bag').textContent = `Bag ${shop.bag}`;
  el.querySelector('.banner').textContent = shop.sale ? `${shop.sale}% off everything, today only` : '';
  el.querySelectorAll('.price').forEach((p, i) => {
    const full = CANDLES[i][1];
    p.innerHTML = shop.sale ? `<s>$${full}</s> $${Math.round(full * (1 - shop.sale / 100))}` : `$${full}`;
  });
}

export function makeShop() {
  const el = document.createElement('div');
  el.className = 'shop';
  el.innerHTML = `<div class="banner"></div><div class="top"><b>Wickhouse</b><span>Candles</span><span>Refills</span><span>Our shop</span><span class="bag"></span></div>
    <h3></h3><p>Six candles, poured by hand in small batches.</p>
    <div class="grid">${CANDLES.map((c) => `<div class="item"><div class="pic" style="--c:${c[6]}">${candle(c)}</div><div class="row"><b>${c[0]}</b><span class="price"></span></div><button type="button" class="add" tabindex="-1">Add to bag</button></div>`).join('')}</div>`;
  el.addEventListener('click', (e) => { if (e.target.closest('.add')) setShop({ bag: shop.bag + 1 }); });
  copies.add(el);
  paint(el);
  return el;
}

// What the demo understands. The real app hands your words to Claude Code; this page only knows these.
const COLORS = {
  red: '#c62f2f', orange: '#d9531e', yellow: '#f2c230', green: '#1d7f46', mint: '#7ee787', teal: '#0f7c7c', blue: '#1f5fd0', navy: '#1d2f63',
  purple: '#6b3fc4', pink: '#d6377f', brown: '#6b4226', gold: '#c48a12', black: '#23201c', white: '#ffffff', grey: '#5c6166', gray: '#5c6166',
};
const inkOn = (hex) => {
  const [r, g, b] = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16));
  return r * 0.299 + g * 0.587 + b * 0.114 > 165 ? '#1b1a17' : '#ffffff';
};

/** Turns a request into steps: what Claude says it's doing, where, and the change. Empty when the demo can't. */
export function understand(words) {
  const steps = [];
  const quoted = words.match(/headline\s*(?:to|say|says|:)?\s*["“']([^"”']{2,60})["”']/i) || words.match(/headline\s*(?:to say|to|say|says|:)\s*(.{2,60})$/i);
  // The new headline's own words aren't instructions: “light the night” doesn't turn the lights off.
  const t = (quoted ? words.replace(quoted[0], '') : words).toLowerCase();
  if (quoted) {
    const text = quoted[1].trim().replace(/^./, (c) => c.toUpperCase());
    steps.push({ at: 'h3', note: 'Rewriting the headline', set: { headline: text }, did: `The headline now says “${text}”`, lines: [1, 1] });
  } else if (/headline|title/.test(t) && /big|large|huge/.test(t)) {
    steps.push({ at: 'h3', note: 'Making the headline bigger', set: { big: true }, did: 'The headline is bigger', lines: [1, 1] });
  } else if (/headline|title|slogan/.test(t)) {
    steps.push({ at: 'h3', note: 'Rewriting the headline', set: { headline: 'Stay up late with something warm' }, did: 'The headline is new', lines: [1, 1] });
  }
  const color = Object.keys(COLORS).find((c) => new RegExp(`\\b${c}\\b`).test(t));
  if (color) steps.push({ at: '.add', note: `Painting the buttons ${color}`, set: { button: COLORS[color], ink: inkOn(COLORS[color]) }, did: `The buttons are ${color}`, lines: [2, 2] });
  if (/\bsale\b|discount|% ?off|percent/.test(t) && !/\b(no|end|stop|remove)\b/.test(t)) {
    const off = Math.min(90, Math.max(5, +(t.match(/(\d{1,2}) ?(%|percent)/)?.[1] ?? 20)));
    steps.push({ at: '.price', note: `Taking ${off}% off`, set: { sale: off }, did: `Everything is ${off}% off, with the old prices crossed out`, lines: [9, 3] });
  } else if (/\bsale\b/.test(t)) steps.push({ at: '.price', note: 'Ending the sale', set: { sale: 0 }, did: 'The sale is over', lines: [3, 9] });
  if (/\b(no|not|off|leave|exit|end|stop|remove|without)\b[^.]*\bdark|\bdark( mode)? off|\blight mode|lights? (back )?on|bright/.test(t)) steps.push({ at: '.top', note: 'Turning the lights on', set: { dark: false }, did: 'The lights are back on', lines: [2, 12] });
  else if (/dark|night|lights? off|off the light/.test(t)) steps.push({ at: '.top', note: 'Turning the lights off', set: { dark: true }, did: 'The shop is dark, and the candles glow', lines: [12, 2] });
  if (/undo|reset|start over|put it back/.test(t)) return [{ at: 'h3', note: 'Putting it back', set: { ...FRESH }, did: 'The shop is back to how it was', lines: [4, 14] }];
  return steps;
}

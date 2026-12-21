// A working model of Shannon Atlast's window, with invented chats. You can use it; the tour drives the same parts.
import { forget, makeShop, setShop, understand } from './shop.js';

export const icon = (name, cls = '') => `<svg class="i ${cls}" aria-hidden="true"><use href="#i-${name}"/></svg>`;
const esc = (s) => s.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
export const calm = matchMedia('(prefers-reduced-motion: reduce)');

export const PROFILES = {
  wick: { name: 'Wickhouse', letter: 'W', color: '#e8833a' },
  hald: { name: 'Halden', letter: 'H', color: '#9b6bf2' },
  pers: { name: 'Personal', letter: 'P', color: '#2fa85a' },
};
const avatar = (p) => `<i class="ava" style="--a:${PROFILES[p].color}">${PROFILES[p].letter}</i>`;

/** Time that only passes while the demo is on screen and not paused, and that can be called off. */
export class Clock {
  constructor(el) {
    this.on = true; this.now = 0; this.waits = new Set();
    // Share of it that has to show before time passes. Most of a short screen counts too.
    this.need = 0.5; this.part = 0; this.fills = false;
    new IntersectionObserver(([e]) => { this.part = e.intersectionRatio; this.fills = e.intersectionRect.height >= innerHeight * 0.6; this.run(); }, { threshold: Array.from({ length: 21 }, (_, n) => n / 20) }).observe(el);
    document.addEventListener('visibilitychange', () => this.run());
  }
  get seen() { return this.fills || this.part >= this.need; }
  get live() { return this.on && this.seen && !document.hidden; }
  run() {
    if (this.frame || !this.live) return;
    let last = performance.now();
    const tick = (t) => {
      this.frame = 0;
      this.now += Math.min(60, Math.max(0, t - last)); last = t;
      for (const w of [...this.waits]) if (this.now >= w.at) { this.waits.delete(w); w.done(); }
      this.onTick?.();
      if (this.live && (this.waits.size || this.onTick)) this.frame = requestAnimationFrame(tick);
    };
    this.frame = requestAnimationFrame(tick);
  }
  wait(ms) {
    return new Promise((done, stop) => { this.waits.add({ at: this.now + ms, done, stop }); this.run(); });
  }
  pause(p) { this.on = !p; this.run(); }
  /** Whatever was waiting never goes on. */
  cancel() { this.hold()(); }
  /** The same in two steps: it all stops now, and is called off when you say so. */
  hold() { const w = [...this.waits]; this.waits.clear(); return () => w.forEach((x) => x.stop(CANCELLED)); }
}
export const CANCELLED = Symbol('cancelled');
export const quietly = (p) => p.catch((e) => { if (e !== CANCELLED) throw e; });

const ORDERS = [
  ['#4821', 'Iris Moreau', 'Fig & Cedar, 2', '$56'], ['#4820', 'Theo Lindqvist', 'Clementine', '$26'], ['#4819', 'Maya Osei', 'Wet Stone', '$34', 1],
  ['#4818', 'Jun Takeda', 'Honey Reed, 3', '$84'], ['#4817', 'Carla Reyes', 'Salt Orchard', '$32'], ['#4816', 'Owen Hart', 'Fig & Cedar', '$28', 1], ['#4815', 'Nadia Karim', 'Plum Smoke, 2', '$60'],
];
const panes = (night) => Array.from({ length: 40 }, (_, n) => {
  const c = n % 8, r = (n / 8) | 0;
  return `<rect x="${120 + c * 120}" y="${56 + r * 76}" width="86" height="50" rx="3" fill="${(night ? ['#ffd27a', '#5b4a8f', '#ffb15c', '#43366e'] : ['#ffffff', '#b9dcf5', '#e9f6ff', '#93c4e6'])[(c * 3 + r * 5 + c * r) % 4]}"/>`;
}).join('');

const PAGES = {
  orders: () => `<div class="pg orders"><h3>Yesterday, 7 orders</h3><div class="tbl">${ORDERS.map((o) => `<div class="tr${o[4] ? ' miss' : ''}"><b>${o[0]}</b><span>${o[1]}</span><span class="what">${esc(o[2])}</span><span>${o[3]}</span><em>${o[4] ? 'Missing' : 'Paid out'}</em></div>`).join('')}</div></div>`,
  north: () => `<div class="pg north"><div class="lead">Halden Studio</div><h3>Northlight</h3><svg viewBox="0 0 1200 440" preserveAspectRatio="xMidYMid slice"><rect class="sky" width="1200" height="440"/><g class="night">${panes(true)}</g><g class="day">${panes(false)}</g></svg><p>A lobby that lights itself with the weather outside.</p><span class="state">Draft</span></div>`,
  trip: () => `<div class="pg trip"><h3>Lisbon, for two</h3><ol><li><b>Saturday morning</b>Tram up to Graça, coffee with the view</li><li><b>Saturday night</b>Dinner in Alfama at 8, booked</li><li><b>Sunday</b>Tiles at the museum, then the river</li></ol></div>`,
  poster: () => `<div class="pg posters"><div class="sheet a"><u></u><b></b><span>Wickhouse</span></div><div class="sheet b"><u></u><b></b><span>Wickhouse</span></div><div class="sheet c"><u></u><b></b><span>Wickhouse</span></div></div>`,
};
const HOSTS = { shop: 'wickhouse.com', orders: 'admin.wickhouse.com', north: 'halden.studio/northlight', trip: 'docs/lisbon', poster: 'claude.ai/design' };

const CHATS = [
  { id: 'shop', project: 'wick', title: 'Spruce up the candle shop', page: 'shop', you: 'Open the candle shop.', claude: 'It’s open, signed in as Wickhouse. What should I change?' },
  { id: 'orders', project: 'wick', title: 'Match orders to payouts', page: 'orders', status: 'working', you: 'Match yesterday’s orders to the payouts. What’s missing?', claude: 'Checking each order against the payout report.' },
  { id: 'north', project: 'hald', title: 'Publish the Northlight page', page: 'north', status: 'needs', you: 'Put the Northlight case study on the site.', claude: 'The page is ready. One thing before it goes live.' },
  { id: 'trip', project: 'pers', title: 'Plan a weekend in Lisbon', page: 'trip', you: 'Plan a relaxed weekend in Lisbon for two.', claude: 'Here’s a slow two days, all within walking distance. Dinner on Saturday is booked.' },
];
const PROJECTS = [['wick', 'Wickhouse'], ['hald', 'Halden Studio'], ['pers', 'Personal']];
const DEVICES = [['Desktop', 1280, 800, 'desk'], ['iPhone 16 Pro', 402, 820, 'phone'], ['Pixel 9', 412, 820, 'phone']];

/** A page on a device at its real width, shrunk to fit. */
export function device([name, w, h, kind], scale) {
  const el = document.createElement('div');
  el.className = `dev ${kind}`;
  el.dataset.name = name;
  el.style.cssText = `--w:${w}px;--h:${h}px;--k:${scale}`;
  el.innerHTML = `<span class="dev-name">${name}</span><div class="dev-body"><div class="dev-screen" tabindex="0" role="region" aria-label="The shop on ${name}"></div></div>`;
  el.querySelector('.dev-screen').append(makeShop());
  return el;
}
/** Scrolling one scrolls the others to the same part of the page. */
export function mirror(root) {
  const screens = () => [...root.querySelectorAll('.dev-screen')].filter((s) => s.offsetParent);
  let leader, rest;
  root.addEventListener('scroll', (e) => {
    const s = e.target;
    if (!s.classList?.contains('dev-screen') || (leader && leader !== s)) return;
    leader = s; clearTimeout(rest); rest = setTimeout(() => { leader = null; }, 140);
    const part = s.scrollTop / Math.max(1, s.scrollHeight - s.clientHeight);
    for (const o of screens()) if (o !== s) o.scrollTop = part * (o.scrollHeight - o.clientHeight);
  }, true);
}

export class ShannonWindow {
  constructor(root) {
    this.root = root;
    this.clock = new Clock(root);
    this.chats = new Map();
    this.made = [['Holiday gift guide', 'Wickhouse · 32 minutes ago'], ['Autumn candle labels', 'Wickhouse · 3 hours ago'], ['Northlight pitch deck', 'Halden Studio · yesterday']];
    root.innerHTML = this.frame();
    this.$ = (s) => root.querySelector(s);
    this.log = this.$('.log'); this.input = this.$('.composer input'); this.ask = this.$('.ask');
    for (const c of CHATS) this.addChat({ ...c });
    mirror(this.$('.canvas-in'));
    this.wire();
    this.reset();
  }

  frame() {
    const nav = (p, label, ic, key = '') => `<button type="button" data-place="${p}">${icon(ic)}<span>${label}</span>${key}</button>`;
    return `<aside class="side"><div class="lights"><i></i><i></i><i></i></div>
      <button type="button" data-do="palette">${icon('search')}<span>Search</span><kbd>⌘K</kbd></button>
      ${nav('library', 'Library', 'book')}${nav('design', 'Design', 'palette')}${nav('scheduled', 'Scheduled', 'clock')}${nav('plugins', 'Plugins', 'puzzle')}
      <div class="sessions"></div><div class="me">${'<i class="ava" style="--a:#6f5cf0">S</i>'}Sam</div></aside>
    <div class="sa-main"><div class="bar">
        <div class="seg" role="group" aria-label="View"><button type="button" data-view-to="chat">${icon('chat')}<span>Chat</span></button><button type="button" data-view-to="both">${icon('split')}<span>Side by side</span></button><button type="button" data-view-to="web">${icon('globe')}<span>Web</span></button></div>
        <span class="chip profile"></span>
        <select class="jump" aria-label="Go to a chat or a place"></select>
        <span class="chip here"><i class="dot"></i><span>Claude is here</span><button type="button" data-do="takeover">Take over</button></span>
        <span class="chip url">${icon('search')}<span></span></span>
        <button type="button" class="ib" data-do="devices" aria-pressed="false" aria-label="Show on several devices" title="Show on several devices">${icon('devices')}</button></div>
      <div class="body">
        <section class="chat"><header><i class="dot"></i><b></b><div class="seg mini" role="group" aria-label="Show as"><button type="button" data-as="chat">Chat</button><button type="button" data-as="terminal">Terminal</button></div></header>
          <div class="log" aria-live="polite"></div>
          <div class="foot"><div class="ask" hidden></div><div class="chips"></div>
          <form class="composer">${icon('plus')}<input type="text" maxlength="90" autocomplete="off" aria-label="Ask Claude in this demo" placeholder="Ask Claude for a change…"><span class="model">Opus 5.5</span><button class="send" aria-label="Send">${icon('up')}</button></form></div></section>
        <section class="page"><div class="view"></div><div class="claude-ptr" hidden><svg viewBox="0 0 24 24"><use href="#i-burst"/></svg><span></span></div></section>
        <section class="canvas" hidden><div class="canvas-in"></div><p>Scroll one. The others follow.</p></section>
        <section class="place" hidden></section>
      </div></div>
    <div class="pal" hidden><div class="pal-box"><label>${icon('search')}<input type="text" autocomplete="off" aria-label="Search the demo" placeholder="Search sessions, tabs, sites and commands"></label><div class="pal-list"></div></div></div>
    <div class="cursor" hidden><svg viewBox="0 0 24 24"><path d="M5 3l14.500 8.200-6.300 1.500-3 5.900z"/></svg></div>`;
  }

  // Chats

  addChat(c) {
    c.log = document.createElement('div'); c.log.className = 'turns';
    c.view = c.page === 'shop' ? makeShop() : Object.assign(document.createElement('div'), { className: 'holder', innerHTML: PAGES[c.page]() });
    c.fresh = () => { c.status = c.start; c.mine = false; c.job = null; c.log.innerHTML = ''; this.you(c, c.you); if (c.claude) this.say(c, c.claude); if (c.page !== 'shop') c.view.innerHTML = PAGES[c.page](); };
    c.start = c.status ?? null;
    this.chats.set(c.id, c);
    return c;
  }
  get chat() { return this.chats.get(this.now); }
  you(c, text) { c.log.insertAdjacentHTML('beforeend', `<div class="you">${esc(text)}</div>`); this.bottom(); }
  say(c, text) { c.log.insertAdjacentHTML('beforeend', `<div class="say">${text}</div>`); this.bottom(); }
  bottom() { if (this.log) this.log.scrollTop = this.log.scrollHeight; }
  status(c, s) { c.status = s; this.drawSide(); this.drawBar(); }

  reset() {
    this.stopped = false;
    for (const id of [...this.chats.keys()]) if (id.startsWith('new')) this.chats.delete(id);
    this.chats.forEach((c) => c.fresh());
    this.open('shop'); this.palette(false); this.as('chat'); this.view('both');
    this.input.value = ''; this.pointer(null); this.cursor(false);
  }

  /** A job Claude does in a chat. Taking over, or starting the tour again, ends it. */
  begin(c) { const job = {}; c.job = job; c.mine = false; this.status(c, 'working'); return () => c.job === job; }
  end(c, alive) { if (!alive()) return; c.job = null; this.status(c, this.chat === c && !this.at ? null : 'done'); }

  open(id) {
    this.now = id;
    const c = this.chat;
    if (c.status === 'done') c.status = null;
    this.place(null); this.devices(false); this.pointer(null);
    this.log.replaceChildren(c.log);
    this.$('.view').replaceChildren(c.view);
    this.$('.chat header b').textContent = c.title;
    this.$('.chips').innerHTML = id === 'shop' ? ['Put everything on sale', 'Make the buttons orange', 'Turn the lights off', 'Change the headline'].map((t) => `<button type="button">${t}</button>`).join('') : '';
    this.input.placeholder = id === 'shop' ? 'Ask Claude for a change…' : c.status === 'needs' ? 'Type your answer…' : 'Ask Claude a question…';
    this.root.style.setProperty('--profile', PROFILES[c.project].color);
    this.drawAsk(); this.drawSide(); this.drawBar(); this.bottom();
  }
  view(v) {
    this.root.dataset.view = v;
    this.root.querySelectorAll('[data-view-to]').forEach((b) => b.setAttribute('aria-pressed', b.dataset.viewTo === v));
    this.drawAsk(); this.bottom();
  }
  as(kind) {
    this.root.dataset.as = kind;
    this.root.querySelectorAll('[data-as]').forEach((b) => b !== this.root && b.setAttribute('aria-pressed', b.dataset.as === kind));
  }

  drawSide() {
    const row = (c) => `<button type="button" class="ses${c.id === this.now && !this.at ? ' on' : ''}" data-chat="${c.id}"><i class="dot ${c.status ?? ''}"></i><span>${esc(c.title)}</span>${c.status ? `<em class="${c.status}">${{ needs: 'Needs you', working: 'Working', done: 'Done' }[c.status]}</em>` : ''}</button>`;
    const all = [...this.chats.values()], needs = all.filter((c) => c.status === 'needs');
    const html = (needs.length ? `<h4>Needs you</h4>${needs.map(row).join('')}` : '')
      + PROJECTS.map(([p, name]) => `<h4>${name}${avatar(p)}</h4>${all.filter((c) => c.project === p && c.status !== 'needs').map(row).join('')}`).join('');
    if (html !== this.drawn) {
      // Rebuilt under the keyboard: it stays on the same row.
      const had = this.$('.sessions').contains(document.activeElement) && document.activeElement.dataset.chat;
      this.$('.sessions').innerHTML = this.drawn = html;
      if (had) this.$(`.sessions [data-chat="${had}"]`)?.focus({ preventScroll: true });
    }
    const jump = this.$('.jump');
    jump.innerHTML = `<optgroup label="Chats">${all.map((c) => `<option value="chat:${c.id}">${esc(c.title)}${c.status === 'needs' ? ' (needs you)' : ''}</option>`).join('')}</optgroup><optgroup label="Places"><option value="place:library">Library</option><option value="place:design">Design</option><option value="place:scheduled">Scheduled</option><option value="place:plugins">Plugins</option></optgroup>`;
    jump.value = this.at ? `place:${this.at}` : `chat:${this.now}`;
    this.root.querySelectorAll('[data-place]').forEach((b) => b.classList.toggle('on', b.dataset.place === this.at));
  }
  drawBar() {
    const c = this.chat, p = PROFILES[c.project];
    this.$('.profile').innerHTML = `${avatar(c.project)}<span>${p.name}</span>`;
    this.$('.url span').textContent = HOSTS[c.page];
    this.$('.here').hidden = !(c.status === 'working' || c.status === 'needs') || !!c.mine;
    this.$('.chat header .dot').className = `dot ${c.status ?? ''}`;
    this.root.classList.toggle('busy', c.status === 'working');
  }

  // Claude's questions

  drawAsk() {
    const c = this.chat, on = c.status === 'needs';
    this.ask.hidden = !on;
    if (on) this.ask.innerHTML = `<b><i class="dot needs"></i>Which cover should it use?</b><div><button type="button" data-answer="night">The lobby at night<span>Darker, shows the lighting</span></button><button type="button" data-answer="day">The daytime front<span>Brighter, shows the building</span></button></div>`;
  }
  async answer(which) {
    const c = this.chat, pg = c.view.querySelector('.north');
    this.you(c, which === 'day' ? 'The daytime front' : 'The lobby at night');
    const alive = this.begin(c), work = this.working(c);
    this.drawAsk();
    pg.classList.toggle('is-day', which === 'day');
    try {
      await this.clock.wait(1500);
      if (!alive()) return;
      pg.querySelector('.state').textContent = 'Live';
      pg.classList.add('live');
      this.say(c, 'Published, with the cover you picked.');
      if (this.chat === c) this.input.placeholder = 'Ask Claude a question…';
    } finally { work.remove(); this.end(c, alive); }
  }
  working(c) {
    const el = document.createElement('div'); el.className = 'work'; el.innerHTML = `<svg viewBox="0 0 24 24"><use href="#i-burst"/></svg><span>Working…</span>`;
    c.log.append(el); this.bottom(); return el;
  }

  // Asking for a change

  async send(text) {
    text = text.trim();
    if (!text) return;
    const c = this.chat;
    if (c.job) return; // Still busy: your words stay in the field.
    this.input.value = '';
    if (c.status === 'needs') {
      if (/\b(day|daytime|bright|brighter|front|second)\b/i.test(text)) return this.answer('day');
      if (/\b(night|dark|darker|lobby|first)\b/i.test(text)) return this.answer('night');
      this.you(c, text);
      return this.say(c, 'I need one of the two covers first: the lobby at night, or the daytime front?');
    }
    this.you(c, text);
    const steps = c.id === 'shop' ? understand(text) : [];
    if (!steps.length) {
      await this.clock.wait(500);
      return this.say(c, c.id === 'shop' ? 'I’m only a demo on a web page, so I know a few tricks: a color, a sale, dark mode or a new headline. In the app, this is Claude Code and you can ask for anything.' : 'This demo can only change the candle shop. Open that chat and ask for a color, a sale or a new headline.');
    }
    this.$('.chips').classList.add('off');
    const alive = this.begin(c), work = this.working(c);
    const show = (el, note) => { if (this.chat === c && !this.at) this.pointer(el, note); };
    try {
      await this.clock.wait(500);
      let plus = 0, minus = 0;
      for (const s of steps) {
        if (!alive()) return;
        work.querySelector('span').textContent = `${s.note}…`;
        show(c.view.querySelector(s.at), s.note);
        await this.clock.wait(950);
        if (!alive()) return;
        setShop(s.set); plus += s.lines[0]; minus += s.lines[1];
        await this.clock.wait(650);
      }
      if (!alive()) return;
      work.remove(); show(null);
      c.log.insertAdjacentHTML('beforeend', `<div class="file">${icon('file')}<b>${steps.length > 1 ? 'shop.html' : 'candles.css'}</b><span><ins>+${plus}</ins> <del>−${minus}</del></span></div>`);
      const did = steps.map((s) => esc(s.did));
      this.say(c, did.length > 1 ? `Done.<ul>${did.map((d) => `<li>${d}</li>`).join('')}</ul>` : `${did[0]}.`);
    } finally { work.remove(); this.end(c, alive); this.$('.chips').classList.remove('off'); }
  }

  /** Claude's own pointer on the page: what it's touching, and why. */
  pointer(el, note) {
    const p = this.$('.claude-ptr');
    this.root.querySelectorAll('.touched').forEach((x) => x.classList.remove('touched'));
    p.hidden = !el;
    if (!el) return;
    el.classList.add('touched');
    const a = el.getBoundingClientRect(), b = this.$('.page').getBoundingClientRect();
    // Below the fold of a small window: the page goes to it first.
    const sc = el.closest('.shop, .pg');
    let moved = 0;
    if (sc && (a.bottom > b.bottom - 20 || a.top < b.top)) {
      const to = Math.max(0, Math.min(sc.scrollHeight - sc.clientHeight, sc.scrollTop + a.top - b.top - b.height * 0.45));
      moved = to - sc.scrollTop;
      sc.scrollTo({ top: to, behavior: calm.matches ? 'auto' : 'smooth' });
    }
    const x = Math.min(b.width - 40, Math.max(14, a.left - b.left + Math.min(a.width * 0.6, 240))), y = Math.min(b.height - 60, Math.max(10, a.top - moved - b.top + a.height * 0.6));
    p.classList.toggle('left', x > b.width - 230);
    p.style.transform = `translate(${x}px, ${y}px)`;
    p.querySelector('span').textContent = note;
  }

  async takeover() {
    const c = this.chat;
    c.mine = true; c.status = null; c.job = null;
    this.pointer(null); this.drawSide(); this.drawBar();
    c.log.querySelector('.work')?.remove();
    this.say(c, 'It’s your tab now. I’ll stop here.');
    this.$('.page').classList.add('yours');
    await this.clock.wait(1200);
    this.$('.page').classList.remove('yours');
  }

  devices(on) {
    const box = this.$('.canvas');
    if (on && this.now !== 'shop') this.open('shop');
    if (on && this.at) this.place(null);
    box.hidden = !on;
    this.root.classList.toggle('on-devices', on);
    this.$('[data-do=devices]').setAttribute('aria-pressed', on);
    const inner = this.$('.canvas-in');
    if (!on) return;
    // As large as fits: the phones alone in a narrow window, the desktop too when there's room.
    const w = this.$('.body').clientWidth, h = this.$('.body').clientHeight, list = w < 640 ? DEVICES.slice(1) : DEVICES;
    const size = (d) => (d[3] === 'desk' ? 0.32 : 0.46);
    const k = Math.min((w - 48 - 26 * (list.length - 1)) / list.reduce((sum, d) => sum + d[1] * size(d), 0), (h - 110) / Math.max(...list.map((d) => d[2] * size(d))), 1.1);
    forget(inner);
    inner.replaceChildren(...list.map((d) => device(d, size(d) * k)));
  }

  // The places in the sidebar

  place(p) {
    this.at = p;
    const el = this.$('.place');
    el.hidden = !p;
    if (!p) return this.drawSide();
    const rows = (list, ic) => list.map(([a, b, right = '']) => `<div class="prow"><i>${icon(ic)}</i><span><b>${esc(a)}</b>${esc(b)}</span>${right}</div>`).join('');
    const made = () => rows(this.made, 'palette');
    el.innerHTML = {
      library: () => `<h3>Library</h3><p>Pages, designs and docs Claude made in your chats on this Mac.</p>${made()}${rows([['Wholesale price list', 'Wickhouse · 2 days ago']], 'file')}`,
      design: () => `<h3>Design</h3><p>Describe what you want. Claude designs it in a new session, and keeps it here.</p><form class="idea"><textarea maxlength="60" rows="2" aria-label="What to design" placeholder="A poster for our candle night…"></textarea><div><span>Starts a new session in Wickhouse</span><button>Start designing</button></div></form><h4>Your designs</h4>${made()}`,
      scheduled: () => `<h3>Scheduled</h3><p>Routines run on this Mac while Shannon is open.</p>${rows([['Morning orders', 'Weekdays at 8:00 AM · Wickhouse', '<em>Ran today</em>'], ['Restock check', 'Every day at 5:30 PM · Wickhouse', '<em>In 2 hours</em>'], ['Client news', 'Every Monday at 9:00 AM · Halden Studio', '<em>Monday</em>']], 'clock')}`,
      plugins: () => `<h3>Plugins</h3><p>Add skills and tools to Claude.</p>${rows(['Brand voice|Write the way your brand writes|1', 'PDF tools|Read, fill in and make PDFs|1', 'Spreadsheets|Work with Excel and CSV files|', 'Image cleanup|Resize, crop and compress pictures|'].map((r) => { const [a, b, on] = r.split('|'); return [a, b, `<button type="button" class="tog" role="switch" aria-checked="${!!on}" aria-label="${a}"></button>`]; }), 'puzzle')}`,
    }[p]();
    this.drawSide();
  }
  async design(idea) {
    idea = idea.trim().replace(/^(an?|the)\s+(poster|flyer|card|banner|page|design)\s+(for|about|of)\s+(our|my|the|a)?\s*/i, '') || 'Candle night';
    const name = idea.replace(/^./, (x) => x.toUpperCase()).slice(0, 34), id = `new${this.chats.size}`;
    const c = this.addChat({ id, project: 'wick', title: `Design: ${name}`, page: 'poster', you: `Design a poster: ${name}`, claude: '' });
    c.fresh();
    this.open(id); this.view('both');
    const alive = this.begin(c), work = this.working(c); work.querySelector('span').textContent = 'Designing three ideas…';
    c.view.querySelectorAll('.sheet b').forEach((b) => { b.textContent = name; });
    try {
      for (const s of c.view.querySelectorAll('.sheet')) { await this.clock.wait(850); if (!alive()) return; s.classList.add('in'); }
      await this.clock.wait(700);
      if (!alive()) return;
      this.say(c, 'Here are three directions. Tell me which one to take further.');
      this.made.unshift([name, 'Wickhouse · just now']); this.made.length = Math.min(4, this.made.length);
    } finally { work.remove(); this.end(c, alive); }
  }

  // ⌘K

  palette(on) {
    this.$('.pal').hidden = !on;
    const f = this.$('.pal input'); f.value = '';
    if (on) { this.find(''); if (!this.touring) f.focus({ preventScroll: true }); }
  }
  find(q) {
    const things = [...[...this.chats.values()].map((c) => [c.title, PROFILES[c.project].name, `chat:${c.id}`, 'chat']),
      ['Design', 'Place', 'place:design', 'palette'], ['Library', 'Place', 'place:library', 'book'], ['Scheduled', 'Place', 'place:scheduled', 'clock'], ['Plugins', 'Place', 'place:plugins', 'puzzle'],
      ['Show on several devices', 'Command', 'do:devices', 'devices']].filter((t) => `${t[0]} ${t[1]}`.toLowerCase().includes(q.toLowerCase()));
    this.$('.pal-list').innerHTML = things.slice(0, 7).map((t, i) => `<button type="button" class="${i ? '' : 'on'}" data-go="${t[2]}">${icon(t[3])}<b>${esc(t[0])}</b><span>${t[1]}</span></button>`).join('') || `<p>Nothing called “${esc(q)}” here.</p>`;
  }
  go(where) {
    this.palette(false);
    const [kind, id] = where.split(':');
    if (kind === 'chat') this.open(id); else if (kind === 'place') this.place(id); else this.devices(true);
    // The keyboard goes where you went.
    const next = kind === 'chat' ? this.input : kind === 'place' ? this.$('.place button, .place textarea') : this.$('.canvas .dev-screen');
    if (!this.touring) next?.focus({ preventScroll: true });
  }

  // Your pointer, when the tour shows it

  cursor(on) { this.$('.cursor').hidden = !on; }
  async point(sel, press = true) {
    const el = typeof sel === 'string' ? this.$(sel) : sel, cur = this.$('.cursor');
    if (!el) return;
    const a = el.getBoundingClientRect(), b = this.root.getBoundingClientRect();
    cur.hidden = !a.width;
    cur.style.transform = `translate(${a.left - b.left + Math.min(a.width * 0.5, 120)}px, ${a.top - b.top + a.height * 0.55}px)`;
    await this.clock.wait(650);
    if (press) { cur.classList.add('press'); await this.clock.wait(160); cur.classList.remove('press'); }
  }
  async type(field, text) {
    field.value = '';
    for (const ch of text) { field.value += ch; field.scrollLeft = 9999; await this.clock.wait(34); }
    await this.clock.wait(350);
  }

  wire() {
    const r = this.root, act = (p) => quietly(Promise.resolve(p));
    r.addEventListener('click', (e) => {
      const b = e.target.closest('button'); if (!b) { if (e.target.classList.contains('pal')) this.palette(false); return; }
      const d = b.dataset;
      if (d.viewTo) { this.place(null); this.devices(false); this.view(d.viewTo); }
      else if (d.chat) this.open(d.chat);
      else if (d.place) this.place(d.place);
      else if (b.dataset.as) this.as(b.dataset.as);
      else if (d.answer) act(this.answer(d.answer));
      else if (d.go) this.go(d.go);
      else if (d.do === 'palette') this.palette(true);
      else if (d.do === 'devices') this.devices(this.$('.canvas').hidden);
      else if (d.do === 'takeover') act(this.takeover());
      else if (b.closest('.chips')) act(this.send(b.textContent));
      else if (b.classList.contains('tog')) b.setAttribute('aria-checked', b.getAttribute('aria-checked') !== 'true');
    });
    r.addEventListener('submit', (e) => {
      e.preventDefault();
      act(e.target.classList.contains('idea') ? this.design(e.target.querySelector('textarea').value) : this.send(this.input.value));
    });
    this.$('.pal input').addEventListener('input', (e) => this.find(e.target.value));
    r.addEventListener('keydown', (e) => {
      if (e.key === 'Escape' && !this.$('.pal').hidden) { this.palette(false); this.$('[data-do=palette]').focus({ preventScroll: true }); }
      if (e.target.closest('.pal label')) {
        const rows = [...r.querySelectorAll('.pal-list button')], at = rows.findIndex((b) => b.classList.contains('on'));
        const step = { ArrowDown: 1, ArrowUp: -1 }[e.key];
        if (step && rows.length) { e.preventDefault(); rows[at].classList.remove('on'); rows[(at + step + rows.length) % rows.length].classList.add('on'); }
        if (e.key === 'Enter' && rows[at]) { e.preventDefault(); this.go(rows[at].dataset.go); }
      }
      if (e.key === 'Enter' && !e.shiftKey && e.target.matches('.idea textarea')) { e.preventDefault(); e.target.form.requestSubmit(); }
    });
    this.$('.jump').addEventListener('change', (e) => this.go(e.target.value));
    // ⌘K works while the window is on screen, wherever you last clicked.
    document.addEventListener('keydown', (e) => {
      if (!(e.metaKey || e.ctrlKey) || e.key.toLowerCase() !== 'k' || !this.clock.seen) return;
      e.preventDefault(); this.onUse?.(); this.palette(true);
    });
  }
}

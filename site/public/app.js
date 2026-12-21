import { ShannonWindow, Clock, PROFILES, quietly, calm, device, mirror, icon } from './window.js';
import { forget, resetShop, setShop, shop } from './shop.js';
import { SCENES } from './scenes.js';

document.documentElement.classList.add('js');
const $ = (s, r = document) => r.querySelector(s);

// Tabs that arrow keys move through. `pick` gets the index.
function tabs(list, pick) {
  const all = [...list.querySelectorAll('[role=tab]')];
  const mark = (i) => {
    all.forEach((t, n) => { t.setAttribute('aria-selected', n === i); t.tabIndex = n === i ? 0 : -1; });
    if (list.scrollWidth > list.clientWidth) list.scrollTo({ left: all[i].offsetLeft - (list.clientWidth - all[i].offsetWidth) / 2, behavior: calm.matches ? 'auto' : 'smooth' });
  };
  all.forEach((t, i) => {
    t.addEventListener('click', () => { mark(i); pick(i); });
    t.addEventListener('keydown', (e) => {
      const to = { ArrowRight: i + 1, ArrowDown: i + 1, ArrowLeft: i - 1, ArrowUp: i - 1, Home: 0, End: all.length - 1 }[e.key];
      if (to === undefined) return;
      e.preventDefault();
      const n = (to + all.length) % all.length;
      all[n].focus(); mark(n); pick(n);
    });
  });
  return { all, mark };
}

// The window at the top: a tour you can watch, or take the mouse from.

const win = new ShannonWindow($('#app'));
const t = win.clock;
// In a narrow window the sidebar is a menu in the toolbar.
const inSide = (sel) => (win.$(sel).offsetParent ? sel : '.jump');
const STORIES = [
  { len: 10000, say: 'Each project has its own browser profile. Open a chat and Claude is already signed in as the right account.', async play() {
    await t.wait(1400);
    for (const c of ['orders', 'north', 'trip']) { await win.point(inSide(`[data-chat=${c}]`)); win.open(c); await t.wait(1900); }
  } },
  { len: 14700, say: 'Ask in plain words. Claude changes the page while you watch.', async play() {
    await t.wait(500); await win.point('.composer input');
    const words = 'Make the buttons green and put everything on sale';
    await win.type(win.input, words); await win.point('.send'); win.cursor(false);
    await win.send(words); await t.wait(1500);
    await win.point('.chips button:nth-child(3)'); win.cursor(false); await win.send('Turn the lights off'); await t.wait(1800);
  } },
  { len: 8600, say: 'Claude works in tabs of its own. Step in whenever you want and the tab is yours.', async play() {
    win.open('orders');
    const rows = win.chat.view.querySelectorAll('.miss');
    const work = win.working(win.chat); work.querySelector('span').textContent = 'Checking payouts…';
    await t.wait(900); win.pointer(rows[0], 'Checking #4819'); await t.wait(1500); win.pointer(rows[1], 'Checking #4816'); await t.wait(1500);
    await win.point('[data-do=takeover]'); await win.takeover(); await win.point(rows[1]); await t.wait(1800);
  } },
  { len: 7500, say: 'When Claude needs you, it asks right where you’re looking.', async play() {
    win.open('north'); win.view('web');
    await t.wait(2000); await win.point('[data-answer=day]'); win.cursor(false); await win.answer('day'); await t.wait(2600);
  } },
  { len: 8200, say: 'One button shows the page on every screen. Scroll one and the rest follow.', async play() {
    await t.wait(700); await win.point('[data-do=devices]'); win.devices(true); win.cursor(false); await t.wait(900);
    const s = win.root.querySelectorAll('.dev-screen')[1], far = s.scrollHeight - s.clientHeight;
    const glide = async (a, b) => { for (let i = 0; i <= 60; i++) { const k = i / 60, e = k < 0.5 ? 2 * k * k : 1 - (2 - 2 * k) ** 2 / 2; s.scrollTop = (a + (b - a) * e) * far; await t.wait(16); } };
    await glide(0, 0.8); await t.wait(500); await glide(0.8, 0); setShop({ button: '#d6377f' }); await t.wait(900); setShop({ button: '#1f5fd0' }); await t.wait(1800);
  } },
  { len: 11400, say: 'Describe a poster, a page or a deck, and pick from what comes back.', async play() {
    await t.wait(600); await win.point(inSide('[data-place=design]')); win.place('design'); await t.wait(500);
    const f = win.$('.idea textarea'); await win.point(f); await win.type(f, 'A poster for our candle night');
    await win.point('.idea button'); win.cursor(false); await win.design(f.value); await t.wait(2600);
  } },
];

const tour = {
  list: $('#tour-tabs'), button: $('#tour-play'), at: 0, run: 0,
  async start(i, on = true) {
    const run = ++this.run;
    this.at = i; this.playing = on;
    t.cancel(); t.pause(false); await null;
    if (run !== this.run) return;
    win.touring = true; win.log.setAttribute('aria-live', 'off'); resetShop(); win.reset(); this.bar.mark(i);
    // The first part happens at the top of the window; the rest needs the message field in view.
    t.need = i ? 0.7 : 0.4;
    this.from = t.now; this.draw();
    if (!on) { win.touring = false; return; }
    await quietly((async () => {
      await STORIES[i].play();
      if (run !== this.run) return;
      // Someone who asked their computer for less motion gets one part at a time, when they press play.
      if (calm.matches) { this.playing = false; win.touring = false; win.cursor(false); return this.draw(); }
      await t.wait(1400);
      if (run === this.run) this.start((i + 1) % STORIES.length);
    })());
  },
  /** You took the mouse: the tour stops where it is. Tidying up waits for your click to land. */
  stop(click) {
    if (!this.playing) return;
    this.run++; this.playing = false; win.touring = false;
    const drop = t.hold(); t.pause(false);
    win.cursor(false); win.pointer(null); win.input.value = '';
    win.log.setAttribute('aria-live', 'polite');
    this.draw();
    if (click) addEventListener('pointerup', () => setTimeout(drop), { once: true }); else drop();
  },
  draw() {
    this.button.innerHTML = this.playing ? `${icon(t.on ? 'pause' : 'play')}<span>${t.on ? 'Pause' : 'Play'}</span>` : `${icon('play')}<span>Play the tour</span>`;
    $('#say').textContent = STORIES[this.at].say;
    $('#yours').textContent = this.playing ? 'Click anywhere in the window to try it yourself.' : matchMedia('(max-width: 1000px)').matches ? 'It’s yours. Ask for a change, or pick another chat at the top.' : 'It’s yours. Ask for a change, switch chats, press ⌘K.';
    this.list.classList.toggle('idle', !this.playing);
  },
};
tour.bar = tabs(tour.list, (i) => tour.start(i));
t.onTick = () => { if (tour.playing) tour.list.style.setProperty('--p', Math.min(1, (t.now - tour.from) / STORIES[tour.at].len)); };
for (const e of ['pointerdown', 'keydown', 'focusin']) win.root.addEventListener(e, (ev) => { if (ev.isTrusted && !(ev.type === 'focusin' && !ev.target.matches(':focus-visible'))) tour.stop(ev.type === 'pointerdown'); }, true);
win.onUse = () => tour.stop();
tour.button.addEventListener('click', () => { if (tour.playing) { t.pause(t.on); tour.draw(); } else tour.start(tour.at); });
tour.start(0, !calm.matches);

// The same question in three projects. The profile a project browses as decides the answer, and you can change it.

const ASKED = {
  wick: [
    ['Pack 3 orders before 2 PM', 'Answer Maya about her refund', 'Wet Stone is nearly sold out'],
    ['Maya: “Where’s my candle?”', 'Supplier: wax ships Tuesday', '2 new reviews, both 5 stars'],
    ['Wax and wicks, $412', 'Boxes and labels, $138', 'Ads, $95'],
  ],
  hald: [
    ['Pick a cover for Northlight', 'Send the March invoice', 'Call with the lighting team at 3'],
    ['Ana: “Love the night photos”', 'Builder: lobby opens on the 12th', 'Invoice 114 was paid'],
    ['Photographer, $600', 'Fonts, $49', 'Train to the site, $32'],
  ],
  pers: [
    ['Dentist at 4:30', 'Book the Lisbon tram tour', 'Water the plants'],
    ['Mum: “Call me when you can”', 'Landlord: boiler check Friday', 'The museum confirmed Sunday'],
    ['Groceries, $286', 'Flights to Lisbon, $240', 'Cinema, $24'],
  ],
};
const MAIL = { wick: 'sam@wickhouse.com', hald: 'sam@halden.studio', pers: 'sam@home.com' };
const SITE = { wick: ['admin.wickhouse.com', 'mail.wickhouse.com', 'admin.wickhouse.com/costs'], hald: ['tasks.halden.studio', 'mail.halden.studio', 'books.halden.studio'], pers: ['calendar.home.com', 'mail.home.com', 'bank.home.com'] };
const three = $('#three'), cards = [...three.querySelectorAll('.acct')], tc = new Clock(three);
let question = 0;
function dress(c) {
  const p = $('select', c).value;
  c.dataset.p = p;
  $('.ava', c).textContent = PROFILES[p].letter;
  $('.mail', c).textContent = MAIL[p];
  $('.addr span', c).textContent = SITE[p][question];
  $('.q', c).textContent = three.querySelectorAll('[role=tab]')[question].textContent;
}
async function answer(c, n = 0) {
  const run = c.run = {};
  dress(c);
  const list = $('ul', c), said = ASKED[c.dataset.p][question];
  list.innerHTML = ''; c.classList.add('busy');
  await quietly((async () => {
    await tc.wait(600 + [250, 800, 0][n]);
    for (const line of said) {
      if (run !== c.run) return;
      list.append(Object.assign(document.createElement('li'), { textContent: line }));
      await tc.wait(380 + n * 60);
    }
  })());
  if (run === c.run) c.classList.remove('busy');
}
tabs(three.querySelector('[role=tablist]'), (q) => { question = q; cards.forEach(answer); });
// The first answers are there from the start; asking again plays it out.
cards.forEach((c, n) => {
  const pick = $('select', c);
  pick.innerHTML = Object.entries(PROFILES).map(([id, p]) => `<option value="${id}">${p.name}</option>`).join('');
  pick.value = c.dataset.p;
  dress(c);
  $('ul', c).innerHTML = ASKED[c.dataset.p][0].map((l) => `<li>${l}</li>`).join('');
  pick.addEventListener('change', () => answer(c));
});

// The feature tour.

const stage = $('#stage'), sc = new Clock(stage), blurb = $('#blurb');
let scene = 0;
async function showScene(i, asked = true) {
  const run = ++scene, s = SCENES[i];
  sc.cancel(); await null;
  $('h3', blurb).textContent = s.title; $('p', blurb).innerHTML = s.text;
  forget(stage);
  stage.innerHTML = `<div class="scene ${s.id}">${s.html}</div>`;
  const el = stage.firstChild;
  const play = s.wire?.(el, sc);
  // Nothing plays unasked for someone who wants less motion.
  if (play && run === scene && (asked || !calm.matches)) quietly(play());
}
const feats = $('#feature-tabs');
feats.innerHTML = SCENES.map((s, i) => `<button type="button" role="tab" aria-controls="stage" aria-selected="${!i}" tabindex="${i ? -1 : 0}">${icon(s.icon)}${s.tab}</button>`).join('');
tabs(feats, (i) => showScene(i));
showScene(0, false);

// Five screens.

const canvas = $('#canvas'), FIVE = [['Desktop', 1280, 800, 'desk', 0.355], ['iPad Air', 820, 1120, 'tab', 0.27], ['iPhone 16 Pro', 402, 840, 'phone', 0.4], ['Pixel 9', 412, 860, 'phone', 0.4], ['Galaxy S25', 360, 760, 'phone', 0.4]];
const build = () => {
  const k = canvas.clientWidth < 760 ? canvas.clientWidth / 480 : Math.min(1, canvas.clientWidth / 1240);
  FIVE.forEach((d, i) => canvas.children[i] ? canvas.children[i].style.setProperty('--k', d[4] * k) : canvas.append(device(d, d[4] * k)));
};
build(); mirror(canvas);
// One copy's buttons are enough for the keyboard: the others do the same thing.
canvas.firstChild.querySelectorAll('.add').forEach((b) => { b.tabIndex = 0; });
new ResizeObserver(build).observe(canvas);
const pick = $('#pick');
pick.innerHTML = FIVE.map((d) => `<button type="button" aria-pressed="true">${d[0]}</button>`).join('');
pick.addEventListener('click', (e) => {
  const b = e.target.closest('button'); if (!b) return;
  const on = b.getAttribute('aria-pressed') !== 'true';
  if (!on && pick.querySelectorAll('[aria-pressed=true]').length === 1) return;
  b.setAttribute('aria-pressed', on);
  canvas.children[[...pick.children].indexOf(b)].hidden = !on;
});
$('#paint').addEventListener('click', (e) => { const b = e.target.closest('button'); if (b) setShop(b.dataset.dark ? { dark: !shop.dark } : { button: b.dataset.c, ink: b.dataset.i || '#ffffff' }); });

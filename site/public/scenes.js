// The feature tour: one small working piece of the app per tab. `wire` returns what plays once when it opens.
import { icon } from './window.js';
import { makeShop, setShop, shop } from './shop.js';

const all = (el, s) => [...el.querySelectorAll(s)];
const press = (group, b) => all(group, 'button').forEach((x) => x.setAttribute('aria-pressed', x === b));

export const SCENES = [
  {
    id: 'move', tab: 'Move in', icon: 'import', title: 'Bring your Chrome with you',
    text: 'Pick a Chrome profile and it moves in: sign-ins, passwords, cards, history, bookmarks and open tabs. Chrome keeps its own copy, and you stay signed in.',
    html: `<div class="panel"><div class="pick2"><button type="button" aria-pressed="true"><i class="ava" style="--a:#e8833a">W</i><span><b>Wickhouse</b>sam@wickhouse.com</span></button><button type="button" aria-pressed="true"><i class="ava" style="--a:#2fa85a">P</i><span><b>Personal</b>sam@home.com</span></button></div>
      <ul class="steps">${['Confirm it’s you', 'Sign-ins', 'Passwords and cards', 'History', 'Bookmarks', 'Open tabs'].map((s) => `<li><i></i>${s}</li>`).join('')}</ul><button type="button" class="go">Import from Chrome</button></div>`,
    wire(el, clock) {
      const go = el.querySelector('.go'), steps = all(el, '.steps li'), who = all(el, '.pick2 button');
      const run = async () => {
        const n = who.filter((b) => b.getAttribute('aria-pressed') === 'true').length;
        if (!n || go.disabled) return;
        go.disabled = true; go.textContent = 'Moving in…';
        steps.forEach((s) => { s.className = ''; });
        for (const s of steps) { s.className = 'now'; await clock.wait(520); s.className = 'ok'; }
        go.textContent = `${n === 1 ? 'One profile' : 'Both profiles'} moved in`; go.disabled = false;
      };
      go.addEventListener('click', () => run().catch(() => {}));
      who.forEach((b) => b.addEventListener('click', () => b.setAttribute('aria-pressed', b.getAttribute('aria-pressed') !== 'true')));
      return async () => { await clock.wait(900); await run(); };
    },
  },
  {
    id: 'lock', tab: 'Passwords', icon: 'key', title: 'Your passwords stay yours',
    text: 'They’re saved in your Mac’s keychain, and you fill one with Touch ID. Claude has no tool that reads the saved ones. It can act on the pages it opens, so keep very sensitive accounts in a profile you don’t give it.',
    html: `<div class="two"><div class="col"><h4>What you see</h4><div class="login"><b>Wickhouse admin</b><label>Email<span>sam@wickhouse.com</span></label><label>Password<span class="pw"></span></label><button type="button" class="touch">${icon('finger')}<span>Fill with Touch ID</span></button></div></div>
      <div class="col"><h4>What a page read gives Claude</h4><pre class="sees"></pre></div></div>`,
    wire(el, clock) {
      const pw = el.querySelector('.pw'), sees = el.querySelector('.sees'), touch = el.querySelector('.touch');
      const draw = (full) => {
        pw.textContent = full ? '••••••••••••' : ''; touch.classList.toggle('ok', full);
        touch.querySelector('span').textContent = full ? 'Filled. Clear it' : 'Fill with Touch ID';
        sees.innerHTML = `<b># Wickhouse admin</b>\n[e1] textbox "Email" value="sam@wickhouse.com"\n[e2] textbox "Password"${full ? ' <mark>(filled)</mark>' : ''}\n[e3] button "Sign in"`;
      };
      let full = false; draw(false);
      touch.addEventListener('click', () => { full = !full; draw(full); });
      return async () => { await clock.wait(1400); if (!full) { full = true; draw(true); } };
    },
  },
  {
    id: 'float', tab: 'Chat on the page', icon: 'chat', title: 'Keep the chat where you’re looking',
    text: 'On a web page the message field can float, sit below, or get out of the way. Press <span class="keys"><kbd>⌘</kbd><kbd>J</kbd></span> to hide it. If Claude needs something, it still tells you.',
    html: `<div class="mini"><div class="mini-page"></div><div class="mini-chat">${icon('plus')}<span>Ask Claude a question…</span><em>Opus 5.5</em></div><div class="mini-line"><i class="dot needs"></i>Claude needs you: which cover?</div></div>
      <div class="opts" role="group" aria-label="Where the chat goes"><button type="button" data-v="float" aria-pressed="true">Floating</button><button type="button" data-v="below" aria-pressed="false">Below the page</button><button type="button" data-v="away" aria-pressed="false">Hidden</button></div>`,
    wire(el, clock) {
      const mini = el.querySelector('.mini'), opts = el.querySelector('.opts');
      el.querySelector('.mini-page').append(makeShop());
      let mine = false;
      const set = (b) => { mini.dataset.v = b.dataset.v; press(opts, b); };
      set(opts.children[0]);
      opts.addEventListener('click', (e) => { const b = e.target.closest('button'); if (b) { mine = true; set(b); } });
      return async () => { for (const i of [1, 2, 0]) { await clock.wait(1700); if (mine) return; set(opts.children[i]); } };
    },
  },
  {
    id: 'term', tab: 'Chat or terminal', icon: 'terminal', title: 'A chat up front, Claude Code underneath',
    text: 'It’s the same conversation either way. Read it as a chat, or switch to the terminal and use every Claude Code command you know.',
    html: `<div class="flip"><div class="opts" role="group" aria-label="Show as"><button type="button" aria-pressed="true">Chat</button><button type="button" aria-pressed="false">Terminal</button></div>
      <div class="face as-chat"><div class="you">The price wraps on small phones. Can you fix it?</div><div class="file">${icon('file')}<b>candles.css</b><span><ins>+2</ins> <del>−1</del></span></div><div class="say">Fixed. Prices now sit under the name on phones, and stay beside it everywhere else.</div></div>
      <pre class="face as-term"><b>&gt;</b> The price wraps on small phones. Can you fix it?

<i>⏺</i> <b>Read</b>(candles.css)
  ⎿  Read 48 lines
<i>⏺</i> <b>Update</b>(candles.css)
  ⎿  Added 2 lines, removed 1 line
       <del>- .row { display: flex }</del>
       <ins>+ .row { display: flex; flex-wrap: wrap }</ins>
<i>⏺</i> Fixed. Prices now sit under the name on phones,
  and stay beside it everywhere else.

<b>&gt;</b> <u></u></pre></div>`,
    wire(el, clock) {
      const opts = el.querySelector('.opts'), flip = el.querySelector('.flip');
      let mine = false;
      const set = (i) => { flip.classList.toggle('term', i === 1); press(opts, opts.children[i]); };
      opts.addEventListener('click', (e) => { const b = e.target.closest('button'); if (b) { mine = true; set([...opts.children].indexOf(b)); } });
      return async () => { await clock.wait(2200); if (!mine) set(1); };
    },
  },
  {
    id: 'files', tab: 'Files', icon: 'file', title: 'Click a file, change it yourself',
    text: 'Any file Claude mentions opens under the chat, with colors and line numbers. Edit it and press <span class="keys"><kbd>⌘</kbd><kbd>S</kbd></span>. Try it: type another color on line 3.',
    html: `<div class="two"><div class="code"><div class="code-top">${icon('file')}candles.css<span class="saved" role="status"></span></div><ol><li><s>.add {</s></li><li>  border-radius: <q>999px</q>;</li><li class="hot">  background: <input type="text" maxlength="7" spellcheck="false" aria-label="Button color as a hex code">;</li><li>  color: <q>white</q>;</li><li>  padding: <q>13px 6px</q>;</li><li><s>}</s></li></ol></div><div class="prev"></div></div>`,
    wire(el) {
      const f = el.querySelector('input');
      f.value = shop.button;
      const page = makeShop();
      el.querySelector('.prev').append(page);
      requestAnimationFrame(() => { page.scrollTop = page.querySelector('.grid').offsetTop - 14; });
      const saved = el.querySelector('.saved');
      f.addEventListener('keydown', (e) => {
        if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 's') { e.preventDefault(); saved.textContent = f.classList.contains('bad') ? 'Not a color yet' : 'Saved'; }
      });
      f.addEventListener('input', () => {
        saved.textContent = 'Edited';
        const ok = /^#([0-9a-f]{6}|[0-9a-f]{3})$/i.test(f.value);
        f.classList.toggle('bad', !ok);
        if (ok) setShop({ button: f.value.length === 4 ? f.value.replace(/[0-9a-f]/gi, '$&$&') : f.value });
      });
    },
  },
  {
    id: 'many', tab: 'Several at once', icon: 'split', title: 'Leave them working',
    text: 'Run as many Claudes as you like, each in its own chat with its own tabs. The dot tells you which one is working, which is done and which needs you, and a notification tells you when you’re elsewhere.',
    html: `<div class="jobs">${[['Match orders to payouts', 'Opened the payout report', 'Checked 7 orders', 'Two payouts are missing'], ['Write the spring newsletter', 'Read the last three issues', 'Picked six candles', 'The draft is ready to read'], ['Find a venue for candle night', 'Compared 9 rooms nearby', 'Two are free on the 14th', 'Is 40 people the limit?']].map(([j, ...did]) => `<div class="job"><header><i class="dot working"></i><b>${j}</b><em>Working</em></header><ul>${did.map((d) => `<li>${d}</li>`).join('')}</ul></div>`).join('')}</div><div class="toast" role="status"><img src="/img/icon.webp" width="34" height="34" alt=""><span><b>Find a venue for candle night</b>Claude needs you: is 40 people the limit?</span></div><button type="button" class="go">Start them again</button>`,
    wire(el, clock) {
      const jobs = all(el, '.job'), toast = el.querySelector('.toast'), go = el.querySelector('.go');
      const set = (j, s, w) => { j.className = `job ${s}`; j.querySelector('.dot').className = `dot ${s}`; j.querySelector('em').textContent = w; };
      const run = async () => {
        go.disabled = true; toast.classList.remove('in'); jobs.forEach((j) => set(j, 'working', 'Working'));
        await clock.wait(1900); set(jobs[1], 'done', 'Done'); await clock.wait(1300); set(jobs[2], 'needs', 'Needs you'); toast.classList.add('in');
        await clock.wait(1700); set(jobs[0], 'done', 'Done'); go.disabled = false;
      };
      go.addEventListener('click', () => run().catch(() => {}));
      return run;
    },
  },
  {
    id: 'sched', tab: 'Scheduled', icon: 'clock', title: 'Have it done before you sit down',
    text: 'Tell Claude what to do and when. It runs on your Mac while Shannon is open, signed in as the right account, so it can read the same pages you can.',
    html: `<div class="panel"><p class="task">Check yesterday’s orders and send me a short summary.</p><div class="opts" role="group" aria-label="How often"><button type="button" aria-pressed="false">Every day</button><button type="button" aria-pressed="true">Weekdays</button><button type="button" aria-pressed="false">Every Monday</button></div>
      <label class="when"><span></span><input type="range" min="0" max="23" value="8" aria-label="Hour of the day"></label><div class="sky"><i></i></div><button type="button" class="go">Run it now</button><div class="result"><i class="dot done"></i><span><b>Morning orders</b>7 orders, $320. Two payouts are missing: #4819 and #4816.</span></div></div>`,
    wire(el, clock) {
      const f = el.querySelector('input'), opts = el.querySelector('.opts'), res = el.querySelector('.result'), go = el.querySelector('.go');
      const draw = () => {
        const h = +f.value, how = opts.querySelector('[aria-pressed=true]').textContent;
        el.querySelector('.when span').textContent = `${how} at ${h % 12 || 12}:00 ${h < 12 ? 'AM' : 'PM'}`;
        f.setAttribute('aria-valuetext', el.querySelector('.when span').textContent);
        const sky = el.querySelector('.sky'), sun = Math.sin(((h - 6) / 12) * Math.PI);
        sky.style.setProperty('--x', `${(h / 23) * 100}%`); sky.style.setProperty('--y', `${62 - sun * 46}%`); sky.style.setProperty('--day', Math.max(0, Math.min(1, sun * 1.6 + 0.2)));
      };
      f.addEventListener('input', draw); opts.addEventListener('click', (e) => { const b = e.target.closest('button'); if (b) { press(opts, b); draw(); } });
      const run = async () => { res.classList.remove('in'); go.disabled = true; go.textContent = 'Claude is on it…'; await clock.wait(1600); res.classList.add('in'); go.textContent = 'Run it now'; go.disabled = false; };
      go.addEventListener('click', () => run().catch(() => {}));
      draw();
    },
  },
];

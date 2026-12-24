// Makes the docs: the pages in docs/ in, plain files out (public/docs). Run it from site/: npm run docs
// It stops when a link or a picture leads nowhere. Whether labels match the app is check-docs.mjs's job.
import fs from 'node:fs'
import path from 'node:path'
import { execFileSync } from 'node:child_process'
import { Marked } from 'marked'
import { slug } from './slug.mjs'

const from = path.resolve('../docs'), to = path.resolve('public/docs')
const HOME = 'https://royjulien.github.io/shannon-atlast/', REPO = 'https://github.com/royjulien/shannon-atlast'
const { released, next } = JSON.parse(fs.readFileSync('docs.json', 'utf8'))
const ahead = released !== next // the docs describe a version nobody can download yet
const plan = JSON.parse(fs.readFileSync(path.join(from, 'pages.json'), 'utf8'))
const esc = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')
const NEXT = /\*?\(next version\)\*?/g
/** Straight quotes to curly ones. `before` is the letter in front of the text. */
const curl = (s, before = ' ') => s.replace(/["']/g, (q, i) => {
    const opens = /[\s([{“‘/]/.test(i ? s[i - 1] : before)
    return q === '"' ? (opens ? '“' : '”') : opens ? '‘' : '’'
})

// ---- The pages

const pages = plan.groups.flatMap(group => group.pages.map(id => {
    const source = fs.readFileSync(path.join(from, id + '.md'), 'utf8')
    const [, top, body] = source.match(/^---\n([\s\S]*?)\n---\n([\s\S]*)$/) ?? (() => { throw Error(`${id}: no title on top`) })()
    const field = name => top.match(new RegExp(`^${name}: (.+)$`, 'm'))?.[1].replace(/^"(.*)"$/, '$1')
    const home = id === 'README'
    return { id, group: group.title, home, title: curl(field('title')), short: curl(field('nav') ?? field('title')), about: curl(field('description')), isNext: ahead && field('next') === 'true',
        body: ahead ? body : body.replace(/ ?\*\(next version\)\*/g, ''), dir: home ? '' : id + '/', md: home ? 'index.md' : id + '.md' }
}))
const byFile = new Map(pages.map(p => [path.join(from, p.id + '.md'), p]))

// The docs' front page lists every page: written into the Markdown, so GitHub shows the list too.
const front = pages.find(p => p.home)
const list = plan.groups.map(g => `## ${g.title}\n\n` + g.pages.filter(id => id !== 'README').map(id => {
    const p = pages.find(p => p.id === id)
    return `- [${p.title}](${id}.md): ${p.about}`
}).join('\n')).join('\n\n')
{
    const file = path.join(from, 'README.md'), old = fs.readFileSync(file, 'utf8')
    const now = old.replace(/<!-- pages[^>]*-->[\s\S]*<!-- \/pages -->/, `<!-- pages: written by site/build/docs.mjs -->\n${list}\n<!-- /pages -->`)
    if (now !== old) fs.writeFileSync(file, now)
    front.body = now.replace(/^---\n[\s\S]*?\n---\n/, '')
}

// ---- Markdown to HTML

const KEY = /^(?:[⌃⌥⇧⌘]+(?:Return|Tab|Space|Delete|click|[^\s⌃⌥⇧⌘])|[⌃⌥⇧⌘]+|Esc|Return|Tab|Space|Delete|[←→↑↓])$/u
/** How wide and high a PNG or WebP is, in its own points. */
function size(file) {
    const b = fs.readFileSync(file), kind = b.toString('latin1', 12, 16)
    if (b.readUInt32BE(0) === 0x89504e47) return [b.readUInt32BE(16), b.readUInt32BE(20)]
    if (kind === 'VP8X') return [b.readUIntLE(24, 3) + 1, b.readUIntLE(27, 3) + 1]
    if (kind === 'VP8 ') return [b.readUInt16LE(26) & 0x3fff, b.readUInt16LE(28) & 0x3fff]
    if (kind === 'VP8L') { const n = b.readUInt32LE(21); return [(n & 0x3fff) + 1, (n >> 14 & 0x3fff) + 1] }
    throw Error(`${file}: only PNG and WebP pictures`)
}
/** Curly quotes in a page's own words, not in its code. */
function quotes(html) {
    let last = ' '
    return html.split(/(<(pre|code|kbd)\b[\s\S]*?<\/\2>|<[^>]+>)/).map((part, i) => {
        if (i % 3 === 2) return '' // the name of the tag
        if (!part) return part ?? ''
        if (i % 3 === 1) { if (/^<\/?(p|li|ul|ol|t[dhr]|h\d|div|figcaption|table)\b/.test(part)) last = ' '; else if (/^<(pre|code|kbd)\b/.test(part)) last = 'x'; return part }
        const text = curl(part.replace(/&quot;/g, '"').replace(/&#39;/g, "'"), last)
        last = part.at(-1)
        return text
    }).join('')
}
const problems = []

function html(page) {
    const up = page.home ? '' : '../'.repeat(page.id.split('/').length), here = path.dirname(path.join(from, page.id))
    const toc = []
    const chip = s => s.replace(/<em>\(next version\)<\/em>/g, '<span class="nx">next version</span>')
    const target = href => {
        if (/^[a-z]+:|^#/.test(href)) return href
        const [file, anchor] = href.split('#'), full = path.resolve(here, file)
        const other = byFile.get(full)
        if (other) return up + other.dir + (anchor ? '#' + anchor : '') || './'
        if (!fs.existsSync(full)) { problems.push(`${page.id}: ${href} isn't there`); return href }
        return `${REPO}/blob/main/${path.relative(path.resolve('..'), full)}${anchor ? '#' + anchor : ''}`
    }
    const marked = new Marked({
        gfm: true,
        renderer: {
            heading({ tokens, depth }) {
                const inside = chip(this.parser.parseInline(tokens)), plain = this.parser.parseInline(tokens, this.parser.textRenderer), id = slug(plain)
                if (depth < 4) toc.push({ id, depth, text: esc(curl(plain.replace(/&[a-z#0-9]+;/g, e => ({ '&amp;': '&', '&#39;': "'", '&quot;': '"', '&lt;': '<', '&gt;': '>' })[e] ?? e)).replace(NEXT, '').trim()) })
                return `<h${depth} id="${id}"><a class="an" href="#${id}" aria-hidden="true" tabindex="-1"></a>${inside}</h${depth}>\n`
            },
            codespan({ text: raw }) { const text = raw.trim(); return KEY.test(text) ? `<kbd>${esc(text)}</kbd>` : `<code>${esc(text)}</code>` },
            code({ text, lang }) { return `<div class="cb"><pre tabindex="0"><code${lang ? ` data-lang="${esc(lang)}"` : ''}>${esc(text)}</code></pre><button type="button" class="cp">Copy</button></div>\n` },
            strong({ tokens }) { return `<strong>${this.parser.parseInline(tokens).replace(/ › /g, ' <i>›</i> ')}</strong>` },
            link({ href, tokens }) {
                const to = target(href), out = /^https?:/.test(to)
                return `<a href="${esc(to)}"${out ? ' class="out"' : ''}>${this.parser.parseInline(tokens)}</a>`
            },
            image({ href, text }) {
                const file = path.resolve(here, href)
                if (!fs.existsSync(file)) { problems.push(`${page.id}: the picture ${href} isn't there`); return '' }
                const [w, h] = size(file)
                const src = `${up}images/${path.relative(path.join(from, 'images'), file)}`
                return `<a class="big" href="${src}"><img src="${src}" alt="${esc(text)}" width="${Math.round(w / 2)}" height="${Math.round(h / 2)}" loading="lazy"></a>`
            },
            paragraph({ tokens }) {
                const inside = chip(this.parser.parseInline(tokens))
                // A picture on its own is a figure, and what it's called is said under it.
                return tokens.length === 1 && tokens[0].type === 'image' ? `<figure>${inside}<figcaption>${esc(tokens[0].text)}</figcaption></figure>\n` : `<p>${inside}</p>\n`
            },
            html({ text }) { return /^\s*<!--/.test(text) ? '' : text },
        },
    })
    const body = quotes(chip(marked.parse(page.body)))
        .replace(/<table>/g, '<div class="tb" tabindex="0" role="region" aria-label="Table"><table>').replace(/<\/table>/g, '</table></div>')
    // Links to a part of a page that isn't there.
    for (const m of page.body.matchAll(/\]\(([^)\s]*)#([^)\s]+)\)/g)) {
        if (/^[a-z]+:/.test(m[1])) continue
        const other = m[1] ? byFile.get(path.resolve(here, m[1])) : page
        if (other && !other.body.split('\n').some(l => /^#{2,4} /.test(l) && slug(l.replace(/^#+ /, '')) === m[2])) problems.push(`${page.id}: no part #${m[2]} in ${m[1] || 'this page'}`)
    }
    return { body, toc, up }
}

// ---- The page around it

const TAU = Math.PI * 2, HM = [[2, 1], [3, 0.75], [5, 0.45], [7, 0.25]]
/** One line of the circle, as on the home page (boards/Site.dc.html), held still: people are reading. */
function line(i, R, A, loose, c, K) {
    const amps = HM.map((w, q) => w[1] * (0.3 + 0.7 * (0.5 + 0.5 * Math.sin(c * (0.55 + 0.29 * i + 0.21 * q) + i * 2.1 + q * 1.3))))
    let d = ''
    for (let j = 0; j <= K; j++) {
        const t = TAU * j / K, env = 0.3 + 0.7 * Math.pow((1 + Math.cos(t - loose)) / 2, 1.4)
        const s = HM.reduce((sum, h, q) => sum + amps[q] * Math.sin(h[0] * t - c * h[0] * (0.42 + 0.06 * i) + i * 2.09 + q * 0.9), 0)
        const r = R + A * env * s / 1.5
        d += (j ? 'L' : 'M') + (50 + r * Math.cos(t)).toFixed(1) + ' ' + (50 + r * Math.sin(t)).toFixed(1)
    }
    return d
}
const ring = `<svg class="ring" viewBox="0 0 100 100" width="28" height="28" aria-hidden="true">${['#D1684E', '#F08A5D', '#E0475B'].map((c, i) => `<path stroke="${c}" d="${line(i, 37, 5, 2.1, 7.4 + i * 0.9, 90)}"/>`).join('')}</svg>`
const icon = {
    search: '<svg class="ic" viewBox="0 0 20 20" width="18" height="18" aria-hidden="true"><circle cx="9" cy="9" r="5.5"/><path d="m13.2 13.2 3.8 3.8"/></svg>',
    menu: '<svg class="ic" viewBox="0 0 20 20" width="20" height="20" aria-hidden="true"><path d="M3 6.5h14M3 13.5h14"/></svg>',
    close: '<svg class="ic" viewBox="0 0 20 20" width="20" height="20" aria-hidden="true"><path d="m5 5 10 10M15 5 5 15"/></svg>',
    fold: '<svg class="ic fo" viewBox="0 0 20 20" width="16" height="16" aria-hidden="true"><path d="m7.5 5 5 5-5 5"/></svg>',
    down: '<svg class="ic" viewBox="0 0 20 20" width="17" height="17" aria-hidden="true"><path d="M10 3v9.5M5.8 8.6 10 12.8l4.2-4.2M3.5 16.6h13"/></svg>',
    left: '<svg class="ic" viewBox="0 0 20 20" width="18" height="18" aria-hidden="true"><path d="M16 10H4m5-5-5 5 5 5"/></svg>',
    right: '<svg class="ic" viewBox="0 0 20 20" width="18" height="18" aria-hidden="true"><path d="M4 10h12m-5-5 5 5-5 5"/></svg>',
}

const nav = (page, up) => plan.groups.map(g => {
    const open = g.title === page.group
    return `<details${open ? ' open' : ''}><summary>${esc(g.title)}${icon.fold}</summary><ul>` + g.pages.map(id => {
        const p = pages.find(p => p.id === id), on = p === page
        return `<li><a href="${up + p.dir || './'}"${on ? ' aria-current="page"' : ''}>${esc(p.short)}</a></li>`
    }).join('') + '</ul></details>'
}).join('')

function shell({ page, title, about, up, url, main, aside = '', md = '' }) {
    const site = up + '../'
    return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(title)}</title>
<meta name="description" content="${esc(about)}">
<link rel="canonical" href="${url}">
${md ? `<link rel="alternate" type="text/markdown" href="${md}">\n` : ''}<meta name="theme-color" content="#000000">
<meta property="og:type" content="article">
<meta property="og:url" content="${url}">
<meta property="og:title" content="${esc(title)}">
<meta property="og:description" content="${esc(about)}">
<meta property="og:image" content="${HOME}og.png">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" type="image/png" href="${site}favicon.png">
<link rel="apple-touch-icon" href="${site}apple-touch-icon.png">
<link rel="preload" href="${site}fonts/jost.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="${up}docs.css">
<script src="${up}docs.js" defer></script>
</head>
<body data-up="${up}">
<a class="skip" href="#text">Skip to the text</a>
<header class="top">
<a class="logo" href="${site}" aria-label="Shannon Atlast, home page">${ring}<img src="${site}logo.svg" alt="" width="168" height="14"></a>
<a class="dl" href="${up || './'}">Docs</a>
<button type="button" class="find" data-find>${icon.search}<span>Search the docs</span><kbd>/</kbd></button>
<a class="btn quiet" href="${REPO}">GitHub</a>
<a class="btn" href="${REPO}/releases/latest/download/Shannon.dmg">${icon.down}Download</a>
<button type="button" class="sq" data-menu aria-label="All pages" aria-expanded="false" aria-controls="side">${icon.menu}${icon.close}</button>
</header>
<div class="lay">
<nav class="side" id="side" aria-label="All pages">${page ? nav(page, up) : ''}</nav>
<main id="text">${main}</main>
${aside}</div>
<dialog class="fd" aria-label="Search the docs"><form method="dialog"><label>${icon.search}<input type="search" placeholder="What are you looking for?" autocomplete="off" spellcheck="false" role="combobox" aria-expanded="false" aria-controls="found" aria-label="Search the docs"></label><button class="sq" aria-label="Close">${icon.close}</button></form><div id="found" role="listbox" aria-label="Pages found"></div><p class="none" role="status"></p></dialog>
</body>
</html>
`
}

const chipNote = ahead ? `<p class="note">These pages show the next version. What ${released}, the one you can download today, can’t do yet is marked <span class="nx">next version</span>.</p>` : ''

function draw(page, i) {
    const { body: made, toc, up } = html(page), body = page.home ? made.replace(/<\/a>: /g, '</a>') : made, before = pages[i - 1], after = pages[i + 1]
    const url = HOME + 'docs/' + page.dir, source = `${REPO}/edit/main/docs/${page.id}.md`, md = up + page.md
    const parts = toc.length > 16 ? toc.filter(t => t.depth === 2) : toc
    const step = (p, name) => p ? `<a class="${name}" href="${up + p.dir || './'}">${name === 'prev' ? icon.left : ''}<span><small>${name === 'prev' ? 'Before' : 'Next'}</small>${esc(p.title)}</span>${name === 'next' ? icon.right : ''}</a>` : '<span></span>'
    const tools = `<div class="tools"><button type="button" data-copy="${md}">Copy for your AI</button><a href="${md}">See it as Markdown</a><a href="${source}">Edit on GitHub</a><a href="${REPO}/issues/new?title=${encodeURIComponent('Docs: ' + page.title)}">Something’s wrong</a></div>`
    const main = `<article class="${page.home ? 'front' : ''}"><h1>${esc(page.title)}${page.isNext ? ' <span class="nx">next version</span>' : ''}</h1><p class="lead">${esc(page.about)}</p>${chipNote}
${body}</article>
<nav class="step" aria-label="Before and next">${step(before, 'prev')}${step(after, 'next')}</nav>
${tools}
<footer>Shannon Atlast is free and open source. It’s an independent project, not made or endorsed by Anthropic, OpenAI, xAI, Google or Apple.</footer>`
    const aside = `<aside class="toc">${parts.length > 1 && !page.home ? `<nav aria-label="On this page"><h2>On this page</h2><ul>${parts.map(t => `<li${t.depth === 3 ? ' class="in"' : ''}><a href="#${t.id}">${t.text}</a></li>`).join('')}</ul></nav>` : ''}${tools}</aside>\n`
    const dir = path.join(to, page.dir)
    fs.mkdirSync(dir, { recursive: true })
    fs.writeFileSync(path.join(dir, 'index.html'), shell({ page, title: page.home ? 'Shannon Atlast docs' : `${page.title} · Shannon Atlast docs`, about: page.about, up, url, main, aside, md }))
    fs.writeFileSync(path.join(to, page.md), `# ${page.title}\n\n${page.about}\n${page.body.replace(/<!--[\s\S]*?-->\n?/g, '')}`)
    return body
}

// ---- What the search looks in: a line per part of a page

/** A row of a table reads "History: Never written." */
const rows = h => h.replace(/<thead>[\s\S]*?<\/thead>/g, '').replace(/<tr>([\s\S]*?)<\/tr>/g, (_, row) => {
    const cells = [...row.matchAll(/<td[^>]*>([\s\S]*?)<\/td>/g)].map(c => c[1].trim()).filter(Boolean), said = cells[0] + (cells.length > 1 ? ': ' + cells.slice(1).join(', ') : '')
    return ` ${said}${/[.!?…]$/.test(said) ? '' : '.'}`
})
const text = h => rows(h).replace(/<(td|th|li|p|tr|h\d|pre)[ >]/g, ' $&').replace(/<[^>]+>/g, '').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, '&').replace(/\s+/g, ' ').trim()
function parts(page, body) {
    if (page.home) return []
    return body.split(/(?=<h[23] id=)/).map(part => {
        const head = part.match(/^<h[23] id="([^"]*)">([\s\S]*?)<\/h[23]>/)
        return [head ? head[1] : '', head ? text(head[2].replace(/<span class="nx">.*?<\/span>/g, '')) : '', text(head ? part.slice(head[0].length) : part)]
    }).filter(p => p[1] || p[2])
}

// ---- All of it

fs.rmSync(to, { recursive: true, force: true })
fs.mkdirSync(to, { recursive: true })
const index = pages.map((p, i) => ({ u: p.dir, t: p.title, g: p.group, d: p.about, s: parts(p, draw(p, i)) }))
fs.writeFileSync(path.join(to, 'search.json'), JSON.stringify(index))
const pictures = path.join(from, 'images')
if (fs.existsSync(pictures)) fs.cpSync(pictures, path.join(to, 'images'), { recursive: true, filter: f => !path.basename(f).startsWith('.') })
const es = (file, out) => execFileSync('npx', ['esbuild', file, '--minify', '--target=safari16', '--log-level=warning', '--outfile=' + out], { stdio: 'inherit' })
es('build/docs.css', 'public/docs/docs.css')
es('build/docs.client.js', 'public/docs/docs.js')

const line1 = p => `- [${p.title}](${HOME}docs/${p.md}): ${p.about}`
fs.writeFileSync('public/llms.txt', `# Shannon Atlast\n\n> A free Mac app: a chat and terminal for Claude, ChatGPT, Grok and Gemini, with a full browser with profiles built in. Each project browses signed in to its own accounts.\n\n${ahead ? `These pages describe the next version. What ${released}, today's download, can't do yet is marked (next version).\n\n` : ''}Everything in one file: ${HOME}llms-full.txt\n\n` + plan.groups.map(g => `## ${g.title}\n\n${pages.filter(p => p.group === g.title).map(line1).join('\n')}`).join('\n\n') + '\n')
fs.writeFileSync('public/llms-full.txt', pages.filter(p => !p.home).map(p => fs.readFileSync(path.join(to, p.md), 'utf8').trim()).join('\n\n---\n\n') + '\n')
fs.writeFileSync('public/sitemap.xml', `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${['', ...pages.map(p => 'docs/' + p.dir)].map(u => `<url><loc>${HOME}${u}</loc></url>`).join('\n')}\n</urlset>\n`)
// A page that isn't there. It can be asked for at any depth, so its links start from the top.
const base = new URL(HOME).pathname
fs.writeFileSync('public/404.html', shell({ page: null, title: 'This page isn’t here · Shannon Atlast', about: 'The page you asked for isn’t on this site.', up: base + 'docs/', url: HOME, main: `<article class="lost"><h1>This page isn’t here</h1><p class="lead">The address may have changed. Search the docs, or start from one of these.</p><p><a href="${base}">The home page</a></p><p><a href="${base}docs/">The docs</a></p></article>` }).replace('<link rel="canonical" href="' + HOME + '">\n', '<meta name="robots" content="noindex">\n').replaceAll(base + 'docs/../', base))

if (problems.length) { console.error(problems.join('\n')); process.exit(1) }
console.log(`docs: ${pages.length} pages, ${(fs.statSync(path.join(to, 'search.json')).size / 1024).toFixed(0)} KB to search`)

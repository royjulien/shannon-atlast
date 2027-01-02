// Checks the docs against the app: every bold label and every shortcut must be in its code, every link and picture
// must lead somewhere, and each page must be listed. Run it with the pages to check, or none for all of them.
//   node site/build/check-docs.mjs [docs/browser/private.md …]
// SHANNON_SOURCES: where the app's code is (several, split by ":"), when it isn't this repository's own.
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { slug } from './slug.mjs'

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..')
const docs = path.join(root, 'docs')
const config = JSON.parse(fs.readFileSync(path.join(root, 'site/docs.json'), 'utf8'))
const plan = JSON.parse(fs.readFileSync(path.join(docs, 'pages.json'), 'utf8'))
const sources = (process.env.SHANNON_SOURCES ?? [path.join(root, 'Sources'), path.join(root, 'Phone/App')].join(':')).split(':')
const notPages = new Set(['WRITING.md'])

const files = (dir, ext) => fs.readdirSync(dir, { withFileTypes: true }).flatMap(e =>
    e.isDirectory() ? files(path.join(dir, e.name), ext) : e.name.endsWith(ext) ? [path.join(dir, e.name)] : [])
const plain = s => s.replace(/[’‘]/g, "'").replace(/[“”]/g, '"').replace(/\u00a0/g, ' ').trim()

/** Every string in Swift code, with \0 where it puts something in. */
function strings(code) {
    const found = []
    let i = 0
    const one = () => {
        const long = code.startsWith('"""', i), end = long ? '"""' : '"'
        let text = ''
        i += end.length
        while (i < code.length && !code.startsWith(end, i)) {
            if (code[i] === '\\') {
                if (code[i + 1] === '(') {
                    let depth = 1
                    i += 2
                    while (i < code.length && depth) {
                        if (code[i] === '"') { one(); continue }
                        if (code[i] === '(') depth++
                        if (code[i] === ')') depth--
                        i++
                    }
                    text += '\0'
                    continue
                }
                text += { n: '\n', t: '\t' }[code[i + 1]] ?? code[i + 1]
                i += 2
                continue
            }
            if (!long && code[i] === '\n') break
            text += code[i++]
        }
        i += end.length
        found.push(text)
    }
    while (i < code.length) {
        if (code.startsWith('//', i)) { i = code.indexOf('\n', i); if (i < 0) break; continue }
        if (code[i] === '"') { one(); continue }
        i++
    }
    return found
}

const escape = s => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
const swift = sources.flatMap(d => files(d, '.swift')).map(f => fs.readFileSync(f, 'utf8'))
const said = new Set(swift.flatMap(strings).map(plain).filter(Boolean))
for (const label of config.labels) said.add(label)
const patterns = [...said].filter(s => s.includes('\0') && s.replace(/\0/g, '').trim().length > 2)
    .map(s => new RegExp('^' + s.split('\0').map(escape).join('.+') + '$', 's'))
const all = [...said].join('\n')

function known(label) {
    const l = plain(label)
    if ([l, l + '…', l.replace(/…$/, ''), l + ':'].some(s => said.has(s)) || patterns.some(p => p.test(l))) return 'yes'
    return new RegExp(`(^|[^\\p{L}])${escape(l)}($|[^\\p{L}])`, 'mu').test(all) ? 'part' : 'no'
}

// Shortcuts: the ones the app shows, and its menus' own.
const order = K => { const k = K.replace('↩', 'Return'); return [...'⌃⌥⇧⌘'].filter(m => k.includes(m)).join('') + k.replace(/[⌃⌥⇧⌘]/g, '').toUpperCase() }
const keys = new Set([...Array.from({ length: 9 }, (_, n) => '⌘' + (n + 1)), ...config.keys.map(order)])
for (const s of said) for (const m of s.matchAll(/[⌃⌥⇧⌘]+(?:Return|Tab|Space|[^\s⌃⌥⇧⌘,.)])/gu)) keys.add(order(m[0]))
// The menus' own (MainMenu.swift): a text that is all keys, "⌘," and "⌃⇥" too.
for (const s of said) if (/^[⌃⌥⇧⌘]+\S$/u.test(s)) keys.add(order(s.replace('⇥', 'Tab')))
for (const code of swift) for (const line of code.split('\n')) {
    const m = line.match(/item\(.*?, ("(?:[^"\\]|\\.)"|left|right|up|down)(?:, (\[[^\]]*\]|\.\w+))?/i)
    if (!m) continue
    const key = { left: '←', right: '→', up: '↑', down: '↓', '"\\t"': 'TAB', '"\\\\"': '\\' }[m[1]] ?? m[1].slice(1, -1).toUpperCase()
    const mods = m[2] ?? '.command'
    keys.add((mods.includes('control') ? '⌃' : '') + (mods.includes('option') ? '⌥' : '') + (mods.includes('shift') ? '⇧' : '') + (mods.includes('command') ? '⌘' : '') + key)
}

const headings = text => new Set(text.replace(/```[\s\S]*?```/g, '').split('\n').filter(l => /^#{2,4} /.test(l)).map(l => slug(l.replace(/^#+ /, ''))))

const listed = new Set(plan.groups.flatMap(g => g.pages).map(p => p + '.md'))
const asked = process.argv.slice(2).map(p => path.relative(docs, path.resolve(p)))
const there = files(docs, '.md').map(f => path.relative(docs, f)).filter(f => !notPages.has(f))
const pages = asked.length ? asked : there
let wrong = 0, loose = 0
const say = (page, line, what) => { wrong++; console.log(`${page}:${line}  ${what}`) }

if (!asked.length) for (const p of listed) if (!there.includes(p)) say(p, 0, 'is in pages.json but not written')
for (const page of pages) {
    const text = fs.readFileSync(path.join(docs, page), 'utf8'), here = path.dirname(path.join(docs, page))
    if (!listed.has(page)) say(page, 0, 'is not in pages.json')
    const top = text.match(/^---\n([\s\S]*?)\n---\n/)
    const title = top?.[1].match(/^title: (.+)$/m)?.[1], about = top?.[1].match(/^description: (.+)$/m)?.[1]
    if (!title) say(page, 1, 'has no title')
    if (!about) say(page, 1, 'has no description')
    else if (about.length > 150) say(page, 1, `description is ${about.length} characters, over 150`)
    let fenced = false
    text.split('\n').forEach((line, n) => {
        const at = n + 1
        if (/^\s*```/.test(line)) { fenced = !fenced; return }
        if (fenced) return
        if (/^# /.test(line)) say(page, at, 'has a # heading: the title at the top is enough')
        if (/—/.test(line)) say(page, at, 'has an em dash')
        const bad = line.match(/\b(simply|seamless(ly)?|powerful|leverage|effortless(ly)?|robust|utilize)\b/i)
        if (bad) say(page, at, `says “${bad[0]}”`)
        const bare = line.replace(/`[^`]*`/g, m => ' '.repeat(m.length))
        for (const m of bare.matchAll(/\*\*(.+?)\*\*/g)) for (const part of m[1].split(' › ')) {
            const k = known(part)
            if (k === 'no') say(page, at, `**${part}** is nowhere in the app`)
            else if (k === 'part') { loose++; if (process.env.LOOSE) console.log(`${page}:${at}  (**${part}** is only part of a longer text)`) }
        }
        for (const m of line.matchAll(/`([^`]+)`/g)) for (const k of m[1].match(/[⌃⌥⇧⌘]+(?:Return|Tab|Space|[^\s⌃⌥⇧⌘])/gu) ?? [])
            if (!keys.has(order(k))) say(page, at, `the shortcut ${k} isn't in the app`)
        for (const m of line.matchAll(/!?\[[^\]]*\]\(([^)\s]+)\)/g)) {
            if (/^[a-z]+:/.test(m[1])) continue
            const [file, anchor] = m[1].split('#')
            const target = file ? path.resolve(here, file) : path.join(docs, page)
            if (!fs.existsSync(target)) {
                if (asked.length && listed.has(path.relative(docs, target))) continue // someone else's, still to come
                say(page, at, `${m[1]} isn't there`)
            } else if (anchor && target.endsWith('.md') && !headings(fs.readFileSync(target, 'utf8')).has(anchor)) say(page, at, `no heading #${anchor} in ${file || 'this page'}`)
        }
    })
}
console.log(wrong ? `\n${wrong} to fix in ${pages.length} pages` : `${pages.length} pages: every label, shortcut and link checks out${loose ? ` (${loose} labels are part of a longer text: LOOSE=1 shows them)` : ''}`)
process.exit(wrong ? 1 : 0)

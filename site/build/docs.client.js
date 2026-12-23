// What moves in the docs: the search, the menu on a phone, copying, and where you are on the page.
(() => {
    const $ = (s, from = document) => from.querySelector(s), all = (s, from = document) => [...from.querySelectorAll(s)]
    const up = document.body.dataset.up

    // ---- Search
    const box = $('.fd'), field = $('input', box), found = $('#found'), none = $('.none')
    let pages, picked = 0
    const open = async () => {
        if (box.open) return
        box.showModal()
        field.select()
        if (pages) return
        try {
            pages = await (await fetch(up + 'search.json')).json()
            for (const p of pages) for (const s of [p, ...p.s]) s.low = Array.isArray(s) ? [s[1], s[2]].map(plain) : [s.t, s.d].map(plain)
            look()
        } catch { none.textContent = 'The search didn’t load. Reload the page to try again.' }
    }
    const plain = s => s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[’‘]/g, "'")
    const start = (text, word) => { // where a word begins with it, or, failing that, where it's in one
        let at = text.indexOf(word), first = at
        while (at > 0 && /[\p{L}\p{N}]/u.test(text[at - 1])) at = text.indexOf(word, at + 1)
        return at >= 0 ? [at, 1] : [first, first >= 0 ? .3 : 0]
    }
    function look() {
        const words = plain(field.value).split(/\s+/).filter(Boolean)
        found.textContent = none.textContent = ''
        picked = 0
        field.setAttribute('aria-expanded', 'false')
        if (!words.length || !pages) return
        const hits = []
        for (const p of pages) {
            const title = words.map(w => start(p.low[0], w)[1])
            let best
            for (const s of p.s) {
                let score = 0
                const missing = words.some((w, i) => {
                    const h = start(s.low[0], w)[1] * 12, t = start(s.low[1], w)[1] * 3, here = title[i] * 9 + h + t
                    score += here
                    return !here
                })
                if (missing) continue
                if (words.length > 1 && (s.low[0] + ' ' + s.low[1]).includes(words.join(' '))) score += 8
                if (!s[0]) score += 2 // the start of the page, when it's as good
                const hit = { p, s, score }
                if (!best) hits.push(best = hit)
                else if (score > best.score) { if (best.score > 14) hits.push({ ...best }); Object.assign(best, hit) }
                else if (score > 14) hits.push(hit)
            }
            if (!best && words.every(w => start(p.low[0] + ' ' + p.low[1], w)[1])) hits.push({ p, s: ['', '', p.d], score: 10 })
        }
        hits.sort((a, b) => b.score - a.score)
        for (const { p, s } of hits.slice(0, 14)) {
            const a = document.createElement('a'), b = document.createElement('b'), t = document.createElement('span')
            a.href = up + p.u + (s[0] ? '#' + s[0] : '')
            a.id = 'hit' + found.children.length
            a.role = 'option'
            a.tabIndex = -1
            b.append(p.t)
            if (s[1]) { const i = document.createElement('i'); i.textContent = ' › ' + s[1]; b.append(i) }
            const text = s[2] || p.d, at = Math.max(0, Math.min(...words.map(w => start(plain(text), w)[0]).filter(n => n >= 0), text.length)), from = at > 70 && at < text.length ? text.indexOf(' ', at - 50) + 1 : 0
            mark(t, (from ? '… ' : '') + text.slice(from, from + 220), words)
            a.append(b, t)
            found.append(a)
        }
        if (hits.length) { field.setAttribute('aria-expanded', 'true'); pick(0) } else none.textContent = `Nothing about “${field.value.trim()}”. Try one word, or another one.`
    }
    function mark(into, text, words) {
        const low = plain(text)
        let i = 0
        while (i < text.length) {
            const next = words.map(w => [low.indexOf(w, i), w.length]).filter(n => n[0] >= 0).sort((a, b) => a[0] - b[0] || b[1] - a[1])[0]
            if (!next || low.length !== text.length) break
            const m = document.createElement('mark')
            m.textContent = text.slice(next[0], next[0] + next[1])
            into.append(text.slice(i, next[0]), m)
            i = next[0] + next[1]
        }
        into.append(text.slice(i))
    }
    function pick(n, show) {
        const list = found.children
        if (!list.length) return
        list[picked]?.setAttribute('aria-selected', 'false')
        picked = (n + list.length) % list.length
        list[picked].setAttribute('aria-selected', 'true')
        field.setAttribute('aria-activedescendant', list[picked].id)
        if (show) list[picked].scrollIntoView({ block: 'nearest' })
    }
    all('[data-find]').forEach(b => b.addEventListener('click', open))
    field.addEventListener('input', look)
    box.addEventListener('click', e => { if (e.target === box || e.target.closest('a')) box.close() })
    found.addEventListener('pointermove', e => { const a = e.target.closest('a'); if (a) pick([...found.children].indexOf(a)) })
    field.addEventListener('keydown', e => {
        if (e.isComposing) return
        if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); pick(picked + (e.key === 'ArrowDown' ? 1 : -1), true) }
        if (e.key === 'Enter') { e.preventDefault(); found.children[picked]?.click() }
    })
    addEventListener('keydown', e => {
        const typing = e.target.closest?.('input, textarea, [contenteditable]')
        if ((e.key === 'k' && (e.metaKey || e.ctrlKey)) || (e.key === '/' && !typing && !e.metaKey && !e.ctrlKey && !e.altKey)) { e.preventDefault(); open() }
        if (e.key === 'Escape' && document.documentElement.classList.contains('menu')) menu(false)
    })

    // ---- All pages, on a phone
    const button = $('[data-menu]')
    const menu = on => { document.documentElement.classList.toggle('menu', on); button.setAttribute('aria-expanded', on) }
    button.addEventListener('click', () => menu(button.getAttribute('aria-expanded') !== 'true'))
    matchMedia('(min-width: 901px)').addEventListener('change', () => menu(false))
    const here = $('.side [aria-current]'), side = $('.side')
    if (here && here.offsetTop > side.clientHeight - 80) side.scrollTop = here.offsetTop - side.clientHeight / 2

    // ---- Copying
    const said = (b, what) => { const was = b.dataset.was ??= b.textContent; b.textContent = what; clearTimeout(b.wait); b.wait = setTimeout(() => { b.textContent = was }, 1800) }
    all('.cp').forEach(b => b.addEventListener('click', () => navigator.clipboard.writeText($('code', b.parentNode).textContent).then(() => said(b, 'Copied'), () => said(b, 'Couldn’t copy'))))
    all('[data-copy]').forEach(b => b.addEventListener('click', async () => {
        try {
            const text = fetch(b.dataset.copy).then(r => { if (!r.ok) throw Error(r.status); return r.text() })
            // Safari and Shannon only let a page copy right at the click: it's handed the text to come.
            await navigator.clipboard.write([new ClipboardItem({ 'text/plain': text.then(t => new Blob([t], { type: 'text/plain' })) })])
            said(b, 'Copied')
        } catch { said(b, 'Couldn’t copy') }
    }))

    // ---- Which part you're reading
    const links = all('.toc li a')
    if (links.length) {
        const heads = links.map(a => document.getElementById(decodeURIComponent(a.hash.slice(1))))
        let waiting
        const see = () => {
            waiting = 0
            let on = heads.findLastIndex(h => h && h.getBoundingClientRect().top < 130)
            if (innerHeight + scrollY > document.documentElement.scrollHeight - 4) on = Math.max(on, heads.findLastIndex(h => h && h.getBoundingClientRect().top < innerHeight * .8))
            links.forEach((a, i) => { a.classList.toggle('on', i === on); i === on ? a.setAttribute('aria-current', 'true') : a.removeAttribute('aria-current') })
        }
        addEventListener('scroll', () => { waiting ||= requestAnimationFrame(see) }, { passive: true })
        see()
    }
})()

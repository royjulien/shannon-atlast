// The links and descriptions stay available with scripting disabled.
const filters = document.querySelector('aside')
const buttons = Array.from(filters.querySelectorAll('button'))
const input = document.querySelector('input')
const clear = document.querySelector('.matches button')
const summary = document.querySelector('[role=status]')
const modes = Array.from(document.querySelectorAll('[data-mode]'))
const results = document.querySelector('.results')
const sections = Array.from(document.querySelectorAll('.results section'))
const items = Array.from(document.querySelectorAll('.item'))
const normalize = text => text.toLowerCase().replace(/[-’‘“”.,?!]/g, ' ')
const index = items.map(row => ({
    row,
    group: row.parentElement.id,
    hasImage: Boolean(row.querySelector('.shot')),
    text: normalize([row.parentElement.id, row.querySelector('h3').textContent, row.querySelector('p').textContent, row.dataset.terms].join(' '))
}))
let category = 'all'
let visual = false

function filter() {
    const words = normalize(input.value).trim().split(/\s+/)
    results.classList.toggle('visual', visual)
    for (const b of modes) b.setAttribute('aria-pressed', String((b.dataset.mode === 'gallery') === visual))
    const counts = { all: 0 }
    let visible = 0
    for (const { row, group, hasImage, text } of index) {
        const eligible = !visual || hasImage
        if (eligible) {
            counts.all++
            counts[group] = (counts[group] || 0) + 1
        }
        row.hidden = !eligible || (category !== 'all' && group !== category) || !words.every(term => text.includes(term))
        if (!row.hidden) visible++
    }
    for (const section of sections) section.hidden = !section.querySelector('.item:not([hidden])')
    filters.querySelector('b').textContent = visual ? 'All screenshots' : 'All features'
    for (const b of buttons) {
        b.setAttribute('aria-pressed', String(b.dataset.filter === category))
        b.querySelector('span').textContent = counts[b.dataset.filter] || 0
    }
    clear.hidden = category === 'all' && !input.value
    const label = visual ? 'screenshot' : 'feature'
    summary.textContent = visible + ' ' + label + (visible === 1 ? '' : 's')
    document.getElementById('empty').hidden = visible !== 0
}

function syncUrl() {
    const url = new URL(location.href)
    if (input.value.trim()) url.searchParams.set('q', input.value.trim())
    else url.searchParams.delete('q')
    if (visual) url.searchParams.set('view', 'gallery')
    else url.searchParams.delete('view')
    url.hash = category === 'all' ? '' : category
    // file: previews may disallow URL changes.
    try { history.replaceState(null, '', url) } catch {}
    filter()
}

function restore() {
    const fragment = location.hash.slice(1)
    category = sections.some(section => section.id === fragment) ? fragment : 'all'
    const params = new URLSearchParams(location.search)
    input.value = params.get('q') || ''
    visual = params.get('view') === 'gallery'
    filter()
}
for (const b of buttons) b.onclick = () => {
    category = b.dataset.filter
    syncUrl()
    if (filters.getBoundingClientRect().top < 42) document.querySelector('.search').scrollIntoView()
}
for (const b of modes) b.onclick = () => {
    visual = b.dataset.mode === 'gallery'
    syncUrl()
}
input.oninput = syncUrl
clear.onclick = () => {
    category = 'all'
    input.value = ''
    syncUrl()
    input.focus()
}
filters.hidden = false
document.querySelector('.search').hidden = false
restore()
window.addEventListener('hashchange', restore)

const byId = id => document.getElementById(id)

// In plain HTML, every view is present and the links scroll to the pictures.
const choices = document.querySelector('.choices')
const tabs = Array.from(choices.querySelectorAll('a'))
const panels = tabs.map(tab => byId(tab.hash.slice(1)))
choices.setAttribute('role', 'tablist')
function selectTab(index) {
    tabs.forEach((tab, i) => {
        tab.setAttribute('aria-selected', String(index === i))
        tab.tabIndex = index === i ? 0 : -1
        panels[i].hidden = index !== i
    })
}
tabs.forEach((tab, index) => {
    tab.id = 'select-' + panels[index].id
    tab.setAttribute('role', 'tab')
    tab.setAttribute('aria-controls', panels[index].id)
    panels[index].setAttribute('role', 'tabpanel')
    panels[index].setAttribute('aria-labelledby', tab.id)
    tab.addEventListener('click', event => {
        event.preventDefault()
        selectTab(index)
    })
    tab.addEventListener('keydown', event => {
        const to = {
            ArrowLeft: (index + tabs.length - 1) % tabs.length,
            ArrowRight: (index + 1) % tabs.length,
            Home: 0,
            End: tabs.length - 1
        }[event.key]
        if (to === undefined) return
        event.preventDefault()
        selectTab(to)
        tabs[to].focus()
    })
})
function revealAnchor() {
    const index = tabs.findIndex(tab => tab.hash === location.hash)
    if (index >= 0) selectTab(index)
    const target = byId(location.hash.slice(1))
    if (target instanceof HTMLDetailsElement) target.open = true
}
selectTab(0)
revealAnchor()
addEventListener('hashchange', revealAnchor)

let messageTimer
function notify(text) {
    clearTimeout(messageTimer)
    byId('status').textContent = text
    messageTimer = setTimeout(() => { byId('status').textContent = '' }, 3000)
}
const copy = byId('copy')
copy.hidden = false
copy.onclick = async () => {
    const command = byId('command')
    try {
        await navigator.clipboard.writeText(command.textContent)
        notify('Homebrew command copied')
    } catch {
        const selection = getSelection()
        selection.selectAllChildren(command)
        notify('Command selected. Copy it from the selection.')
    }
}

// Use a share action on phones. A narrow desktop window can still download the Mac app.
if (/iPhone|iPad|Android/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)) {
    document.querySelectorAll('.download').forEach(button => { button.hidden = true })
    document.querySelectorAll('.share').forEach(button => {
        button.hidden = false
        button.onclick = async event => {
            event.preventDefault()
            if (navigator.share) {
                try { return await navigator.share({ title: 'Shannon Atlast', url: button.href }) }
                catch (error) { if (error.name === 'AbortError') return }
            }
            try {
                await navigator.clipboard.writeText(button.href)
                notify('Link copied. Open it on your Mac.')
            } catch {
                window.prompt('Copy this link to your Mac', button.href)
            }
        }
    })
}

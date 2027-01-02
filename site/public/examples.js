// The three examples are local simulations. No sign-in, storage or network actions.
(() => {
    const find = id => document.getElementById(id)
    const buttons = selector => [...document.querySelectorAll(selector)]
    const pressed = (items, active) => items.forEach((b, i) => b.setAttribute('aria-pressed', String(i === active)))

    // Each project has its own draft, including any edits made before switching.
    const mail = [
        ['orders@northlight.example', 'When does our order ship?', 'Priya Shah · 9:41 AM', 'Hi Priya, your blankets ship Friday and arrive Monday morning.'],
        ['ana@home.example', 'Dinner on Saturday?', 'Sam Ortiz · 9:45 AM', 'Hi Sam, we’d love to come. We’ll bring dessert!']
    ]
    const projects = buttons('[data-inbox]')
    const drafts = mail.map(row => row[3])
    let project = 0

    function switchInbox(index) {
        project = index
        pressed(projects, index)
        const [from, subject, customer] = mail[index]
        find('sender').textContent = from
        find('subject').textContent = subject
        find('customer').textContent = customer
        find('draft-label').textContent = 'Claude’s draft for ' + projects[index].lastChild.textContent
        find('draft').value = drafts[index]
    }

    projects.forEach((b, i) => { b.onclick = () => switchInbox(i) })
    find('draft').oninput = event => { drafts[project] = event.target.value }
    find('reset-mail').onclick = () => {
        mail.forEach((row, i) => { drafts[i] = row[3] })
        switchInbox(0)
    }
    switchInbox(0)

    // A view change only changes visibility. Each linked chat can recall a page
    // and each linked page can recall its chat, independently of the layout.
    const layout = document.querySelector('.pairing')
    const modes = buttons('[data-layout]')
    const chats = buttons('[data-chat]')
    const pages = buttons('[data-page]')
    const chain = find('pair-toggle')
    const tasks = [
        ['Use the mountain shot for our gift cards.', 'I updated the gift card page. The preview is ready.', 'gift-cards.html', 'Northlight', 'Give a little', 'warmth.'],
        ['Put the breakfast menu on the café’s home page.', 'Breakfast is first on the page. I added the new opening hours.', 'breakfast.html', 'Harbor Café', 'Saturday', 'breakfast.']
    ]
    let chat = 0, page = 0
    const links = [0, 1]

    function renderPair(note) {
        const { view, front } = layout.dataset
        const matched = links[chat] === page
        pressed(chats, chat)
        pressed(pages, page)
        pressed(modes, modes.findIndex(b => b.dataset.layout === view))
        chain.setAttribute('aria-pressed', String(matched))
        chain.title = matched ? 'Unlink this page' : 'Link this page'
        const activeChat = view === 'chat' || (view === 'stack' && front === 'chat')
        const flip = find('flip')
        flip.textContent = activeChat ? 'Show page' : 'Show chat'
        document.querySelector('.mini-chat').hidden = view !== 'side' && !activeChat
        document.querySelector('.mini-web').hidden = view !== 'side' && activeChat
        chain.hidden = view !== 'side'
        flip.hidden = view !== 'stack'
        find('prompt').textContent = tasks[chat][0]
        find('result').textContent = tasks[chat][1]
        find('filename').textContent = tasks[chat][2]
        find('shop-name').textContent = tasks[page][3]
        const accent = document.createElement('i')
        accent.textContent = tasks[page][5]
        find('shop-title').replaceChildren(tasks[page][4] + ' ', accent)
        document.querySelector('.site-preview').dataset.site = page
        const tips = {
            chat: '⌃⌘1 · Choose a chat, then switch to Web to find its page.',
            web: '⌃⌘4 · Choose a tab, then switch to Chat to find its conversation.',
            stack: '⌃⌘3 · Use the narrow edge to bring the other card forward.',
            side: !matched ? 'Click the chain to pair the current chat and page.'
                : links.includes(null) ? 'This chat and page are paired. Use the chain to unlink them.'
                : 'Try the ' + chats[1 - chat].textContent + ' chat, then the ' + pages[page].textContent + ' tab. Each opens its match.'
        }
        find('pair-tip').textContent = note || tips[view]
    }

    chats.forEach((b, i) => {
        b.onclick = () => {
            chat = i
            if (links[i] !== null) page = links[i]
            renderPair(links[i] !== null ? 'Opening ' + b.textContent + ' brings back the ' + tasks[page][3] + ' page.' : 'This chat is unpaired. The current page stays in place.')
        }
    })
    pages.forEach((b, i) => {
        b.onclick = () => {
            page = i
            const paired = links.indexOf(page)
            if (paired >= 0) chat = paired
            renderPair(paired >= 0 ? 'Opening ' + b.textContent + ' brings back the ' + chats[chat].textContent + ' chat.' : 'This tab is unpaired. The current chat stays in place.')
        }
    })
    modes.forEach(b => {
        b.onclick = () => {
            if (layout.dataset.view !== 'stack') layout.dataset.front = layout.dataset.view === 'web' ? 'web' : 'chat'
            layout.dataset.view = b.dataset.layout
            renderPair()
        }
    })
    find('flip').onclick = () => {
        layout.dataset.front = layout.dataset.front === 'chat' ? 'web' : 'chat'
        renderPair()
    }
    chain.onclick = () => {
        const unlink = links[chat] === page
        const other = links.indexOf(page)
        if (other !== -1) links[other] = null
        links[chat] = unlink ? null : page
        renderPair(unlink ? 'Unlinked. Switch chats, then come back. This chat will leave the current page open.' : 'Paired. Opening either one now brings back the other.')
    }
    find('reset-pair').onclick = () => {
        links[0] = 0
        links[1] = 1
        chat = page = 0
        layout.dataset.view = 'side'
        layout.dataset.front = 'chat'
        renderPair()
    }
    renderPair()

    // Questions only change this example. The underlying page stays put.
    const indicator = find('indicator')
    const feedback = document.querySelector('.feedback')
    const initialHelp = feedback.textContent
    const questions = buttons('.question')
    function setMenu(open) {
        indicator.setAttribute('aria-expanded', String(open))
        find('requests').hidden = !open
    }
    function countRequests() {
        const pending = questions.filter(q => !q.classList.contains('answered')).length
        indicator.lastElementChild.textContent = ['2 working', '1 needs you', '2 need you'][pending]
        indicator.classList.toggle('clear', pending === 0)
        return pending
    }
    indicator.onclick = () => setMenu(find('requests').hidden)
    questions.forEach(q => {
        const choices = q.querySelector('div')
        const resolution = document.createElement('output')
        q.append(resolution)
        for (const b of choices.children) {
            b.onclick = () => {
                q.classList.add('answered')
                resolution.textContent = 'Your answer · ' + b.textContent
                choices.hidden = true
                const remaining = countRequests()
                feedback.textContent = remaining ? 'One question left. Your other work stays open.' : 'Both questions answered without opening a chat.'
                const next = document.querySelector('.question:not(.answered) button') || find('reset-alerts')
                next.focus({ preventScroll: true })
            }
        }
    })
    find('reset-alerts').onclick = () => {
        questions.forEach(q => {
            q.classList.remove('answered')
            q.querySelector('div').hidden = false
            q.querySelector('output').textContent = ''
        })
        feedback.textContent = initialHelp
        setMenu(true)
        countRequests()
    }
    document.querySelectorAll('.example').forEach(el => { el.hidden = false })
})()

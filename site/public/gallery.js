(() => {
    const byId = id => document.getElementById(id)
    // Every tour stop uses the same source, alt text and caption as its inline picture.
    const gallery = byId('gallery')
    const stage = gallery.querySelector('.stage')
    const picture = byId('picture')
    const links = Array.from(document.querySelectorAll('.shot'))
    let shots = []
    const recording = byId('recording')
    const motion = byId('motion')
    let current = 0

    function zoom(on) {
        stage.classList.toggle('zoomed', on)
        byId('zoom').textContent = on ? 'Zoom out' : 'Zoom in'
        stage.scrollTop = stage.scrollLeft = 0
    }

    function playSession(playing) {
        picture.src = playing ? recording.href : 'pictures/desk-still.webp'
        motion.textContent = playing ? 'Stop' : 'Replay'
    }

    function show(index, demo = false) {
        current = (index + shots.length) % shots.length
        const shot = shots[current]
        gallery.querySelector('.controls').hidden = shots.length < 2 && !demo
        zoom(false)
        motion.hidden = !demo
        if (demo) {
            playSession(true)
            picture.alt = 'Claude Code adds a gift card page and tries a purchase while Codex works on the cart.'
            byId('counter').textContent = 'Shannon Atlast'
            byId('title').textContent = 'The original shop demo'
            byId('description').textContent = 'Watch the two chats run in parallel. This scripted recording shows the original storefront, before the mountain artwork.'
        } else {
            picture.src = shot.href
            picture.alt = shot.querySelector('img').alt
            byId('counter').textContent = 'Shannon Atlast  /  ' + (current + 1) + ' of ' + shots.length
            const guide = shot.parentElement.querySelector('.guide-link')
            byId('title').textContent = guide ? guide.querySelector('h3').textContent : shot.dataset.title
            byId('description').textContent = guide ? guide.querySelector('p').textContent : shot.dataset.note
            if (guide) {
                const docs = document.createElement('a')
                docs.href = guide.href
                docs.textContent = 'Read the guide'
                byId('description').append(' ', docs)
            }
        }
        gallery.scrollTop = 0
    }

    function opener(link) {
        link.setAttribute('aria-haspopup', 'dialog')
        link.addEventListener('click', event => {
            if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
            event.preventDefault()
            // Filters hide entire feature rows. Leave the home page's tab panels in the tour.
            shots = links.filter(item => !item.closest('.item[hidden]'))
            show(Math.max(0, shots.indexOf(link)), link === recording)
            gallery.showModal()
        })
    }

    if (typeof gallery.showModal === 'function') {
        links.forEach(opener)
        if (recording) {
            opener(byId('take-tour'))
            opener(recording)
            motion.onclick = () => playSession(picture.src !== recording.href)
            if (location.hash === '#product-tour') byId('take-tour').click()
        }
        gallery.addEventListener('close', () => picture.removeAttribute('src'))
        byId('prev').onclick = () => show(current - 1)
        byId('next').onclick = () => show(current + 1)
        byId('dismiss').onclick = () => gallery.close()
        byId('zoom').onclick = () => zoom(!stage.classList.contains('zoomed'))
        picture.addEventListener('click', event => {
            if (stage.classList.contains('zoomed')) return zoom(false)
            const bounds = picture.getBoundingClientRect()
            const scale = Math.min(bounds.width / picture.naturalWidth, bounds.height / picture.naturalHeight)
            const x = .5 + (event.clientX - bounds.left - bounds.width / 2) / (picture.naturalWidth * scale)
            const y = .5 + (event.clientY - bounds.top - bounds.height / 2) / (picture.naturalHeight * scale)
            zoom(true)
            stage.scrollLeft = x * picture.offsetWidth - stage.clientWidth / 2
            stage.scrollTop = y * picture.offsetHeight - stage.clientHeight / 2
        })
        gallery.addEventListener('keydown', event => {
            if (stage.classList.contains('zoomed') && event.target === stage) return
            if (event.key === 'ArrowLeft') show(current - 1)
            if (event.key === 'ArrowRight') show(current + 1)
        })
        gallery.addEventListener('click', event => {
            if (event.target === gallery) gallery.close()
        })
    }
})()

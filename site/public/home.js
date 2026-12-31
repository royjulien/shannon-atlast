// The home page's four small jobs. Everything on the page can be read without them.
const $ = id => document.getElementById(id)

// Play and Stop, for the moving picture under the headline. It starts still where Reduce Motion is on.
const film = $('film').querySelector('img'), source = $('film').querySelector('source'), play = $('play')
let playing = !matchMedia('(prefers-reduced-motion: reduce)').matches
const say = () => { play.textContent = playing ? 'Stop' : 'Play' }
play.hidden = false
say()
play.onclick = () => {
    playing = !playing
    source.remove() // from now on the button decides, not the setting
    film.src = playing ? 'pictures/desk.webp' : 'pictures/desk-still.webp'
    say()
}

$('copy').onclick = async () => {
    try { await navigator.clipboard.writeText('brew install --cask royjulien/tap/shannon-atlast') } catch { return }
    $('copy').textContent = 'Copied'
    setTimeout(() => { $('copy').textContent = 'Copy' }, 2000)
}

// The five trips: one open at a time, each with its picture.
const trips = [...$('trips').querySelectorAll('button')]
for (const button of trips) button.onclick = () => {
    for (const b of trips) {
        b.setAttribute('aria-expanded', b === button)
        $(b.getAttribute('aria-controls')).hidden = b !== button
    }
    $('trip').src = button.dataset.pic
    $('trip').alt = button.dataset.alt
}

// On a phone, there's no app to download: send the page to the Mac instead.
for (const link of document.querySelectorAll('.send')) link.onclick = async event => {
    event.preventDefault()
    if (navigator.share) return navigator.share({ title: 'Shannon Atlast', url: link.href }).catch(() => {})
    try { await navigator.clipboard.writeText(link.href) } catch { return }
    link.textContent = 'Link copied'
}

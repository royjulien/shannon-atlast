# The website

`public/` is the website, as plain files: the home page, the feature guide and the docs under `docs/`. GitHub Pages puts it online
each time something here or in `../docs` changes on `main` (`.github/workflows/website.yml`).

## The home page

Edit `public/index.html`, `home.css` and `home.js` directly. The page works without the scripts. Its pictures are in `public/pictures`, and a few come from `../docs/images`, so make the docs
once before you look at it:

    cd site
    npm install
    npm run docs
    python3 -m http.server -d public

The images use real app captures with scripted chats, shops, mail and people. Keep personal data out of the pictures.
`workspace.webp` pairs the captured app with an illustrated shop in its browser pane. The mountains, café artwork and decorative backdrop
are AI-generated. The original storefront is still available through **Play recording**.
It only plays on request. **Stop** returns to the still.

The shared viewer in `gallery.js` uses the page's `.shot` links in order. Each one needs a direct image link, alt text, `data-title` and
`data-note`. The `#product-tour` link also opens it. To test, open the tour, try both arrow keys, zoom in,
press Escape and check that focus returns. With JavaScript off, images open directly and all four workspace
views stay visible. Keep `public/card.png` and `../brand/social-card.png` in sync for link previews.

## Examples and feature guide

The three examples use `examples.css` and `examples.js`. The accounts and questions are fictional. All state stays
in memory. Check that edits stay with each project, that both directions of a tab link work in all four layouts
and that each answer updates the menu bar. Reset each example. Without scripting, the page shows the real captures.

Edit entries directly in `public/features.html`. Each item has a documentation link and searchable terms. It can
also link to a homepage example or include a screenshot. The screenshot viewer uses the heading and description
of the same entry. Test the list and `features.html?view=gallery` with category and keyword filters together.
Check the feature counts on the homepage and in the README after adding or removing entries.

## The docs

They're written as plain Markdown in `../docs`, so they read well on GitHub too. How to write a page is in
[docs/WRITING.md](../docs/WRITING.md), and `docs/pages.json` puts the pages in order.

    npm run docs      # makes public/docs, the search, llms.txt and the page for a wrong address
    npm run check     # looks up every label and shortcut in the app's code, and follows every link

`npm run docs` also writes the list of pages in `../docs/README.md`. What it puts in `public/` isn't kept in Git:
GitHub makes it again when it puts the site online.

`docs.json` says which version people can download (`released`) and which one the docs describe (`next`). While
they differ, each page says so, and what's new is marked *next version*. When a version is out, set both to it:
the marks go by themselves on the website, and out of the Markdown by hand. `npm run check` reads the app's code in
`../Sources`; if the docs describe a version from another branch, point `SHANNON_SOURCES` at its `Sources` folder.

# The website

`public/` is the website, as plain files: the home page, and the docs under `docs/`. GitHub Pages puts it online
each time something here or in `../docs` changes on `main` (`.github/workflows/website.yml`).

## The home page

It is made from the four boards in `boards/`, which come from the design canvas: the page (`Site`), and the
three live demos in it (`Window`, `Fleet`, `Team`).

To change it, replace a board, then:

    cd site
    npm install
    npm run build

`build/compile.mjs` turns the boards into small [Preact](https://preactjs.com) parts. `build/build.mjs` draws the
page once, so it reads without waiting for the scripts, and writes `public/`. Don't edit `index.html`, `app.js`,
`site.css` or `licenses.txt` in `public/` by hand: the next build writes over them.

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

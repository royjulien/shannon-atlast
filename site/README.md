# The website

`public/` is the website, as plain files. GitHub Pages puts it online each time it changes on `main`
(`.github/workflows/website.yml`).

It is made from the four boards in `boards/`, which come from the design canvas: the page (`Site`), and the
three live demos in it (`Window`, `Fleet`, `Team`).

To change it, replace a board, then:

    cd site
    npm install
    npm run build

`build/compile.mjs` turns the boards into small [Preact](https://preactjs.com) parts. `build/build.mjs` draws the
page once, so it reads without waiting for the scripts, and writes `public/`. Don't edit `index.html`, `app.js`,
`site.css` or `licenses.txt` in `public/` by hand: the next build writes over them.

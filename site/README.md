# The website

`public/` is the website, as plain files: the home page, and the docs under `docs/`. GitHub Pages puts it online
each time something here or in `../docs` changes on `main` (`.github/workflows/website.yml`).

## The home page

Plain files, written by hand: `public/index.html`, `home.css` and `home.js`. Nothing builds them, and the page can be
read without the script. Its pictures are in `public/pictures`, and a few come from `../docs/images`, so make the docs
once before you look at it:

    cd site
    npm install
    npm run docs
    python3 -m http.server -d public

The pictures show the real app, with scripted chats and made-up shops, mail and people. Keep it that way: nothing real
goes in a picture. A moving picture has a still one next to it, for people who have Reduce Motion on.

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

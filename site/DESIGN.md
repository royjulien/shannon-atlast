# Design

The icon's halo sets the world: one flat field of mint, ink type on it, and the app's real dark window as the loudest object on the page.

- **Color.** `--mint #7ee787` owns the first and last screens and everything selected. `--ink #0b2014` is text and main buttons. `--paper #f7fcf7` is the ground between. Each account has a ground of its own: orange `#ffc48c`, violet `#cdbcff`, green `#9fe3b4`. Terracotta means Claude, blue means the browser. The demos use the app's own greys (`Look.swift`).
- **Type.** Funnel Display for headings, Funnel Sans for text, both in `public/fonts`. The demos use the system font, as the app does, and the invented shop has its own (Avenir Next).
- **Shape.** Pills for choices, 14 to 26 px corners for panels. No cards as page structure, no labels over headings.
- **Motion.** Motion shows the product working. One entrance: the halo is drawn over "baby". Demos run only while on screen, stop the moment someone uses them, and wait for Play when the computer asks for less motion.
- **Files.** `shop.js` is the invented shop, one state shared by every copy. `window.js` is the model of the app. `scenes.js` holds the feature tour. `app.js` ties them to the page.

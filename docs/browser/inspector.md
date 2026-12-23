---
title: Look inside a page
description: Open Safari's Web Inspector beside the page to see its code, its errors and what it loads.
---

The Web Inspector shows what a page is made of. If you build websites, it's the same one Safari has, with the keys Chrome uses.

## Open it

| You want | Keys | Menu |
| --- | --- | --- |
| To open it or close it | `⌥⌘I` | **Web › Web Inspector** |
| To pick something on the page | `⇧⌘C` | **Web › Inspect an Element** |
| To see the console | `⌥⌘J` | **Web › Console** |

You can also click the 3 dots at the end of the address and pick **Look inside the page**. Or right-click something on the page and pick Inspect Element.

It opens beside the page, on the right.

![The inspector sits beside the page](../images/inspector.webp)

## Find the code of something you see

1. Press `⇧⌘C`.
2. Move over the page. Each part lights up, with its name and its size.
3. Click the one you want. Its code and its styles show in the inspector.

You can change a style or a word there and see it on the page right away. Reload, and your changes are gone.

## See what went wrong

- The console (`⌥⌘J`) shows the page's errors. You can type JavaScript in it too.
- The Network part shows each file the page loads, how big it is and how long it took. Open the inspector first, then reload the page.
- The Storage part shows the cookies and what the site saved on your Mac.

## Put it somewhere else

Drag the edge between the page and the inspector to make it wider. The buttons at the top of the inspector move it to the bottom, or to a window of its own. It opens there the next time.

It stays with its page. Go to another tab and it's out of the way, come back and it's there.

## Show it to your AI

Nothing in the inspector goes to your AI by itself. Copy an error and paste it in the message field.

You often don't have to. Your AI can open the page in its own tab and read the console there. Try "Open `localhost:3000` and tell me what the console says." See [What your AI can do on a page](../web-for-ai/tools.md) and [Fix a page](../recipes/fix-a-page.md).

## Good to know

- It's Safari's inspector, so some panels have other names than in Chrome. Chrome's own extras, like Lighthouse, aren't in it.
- To see the page as a phone shows it, use [other screens](screens.md).

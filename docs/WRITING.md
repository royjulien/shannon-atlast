# How these docs are written

For anyone, person or AI, who adds a page.

**Words.** A fifth grader should get it. Short sentences, one idea each. Say what the reader does and what happens then. No "simply", "seamless", "powerful", "leverage". No em dashes. American spelling. Numbers as digits.

**Names.** The app is Shannon Atlast on the first line of a page that needs it, then Shannon. The browser is "the browser" or "Shannon's browser", never "Atlast". Say "your AI" when it's true for all of them. Say Claude, Codex, Grok, Antigravity or Gemini when it's only true for that one, and say so out loud: "Claude only."

**Bold is what's on the screen.** `**Kept together**` must be the exact words in the app, capitals included. `node site/build/check-docs.mjs` looks each one up in the app's code and fails if it isn't there. Paths are written `**Settings › General**`. Never use bold for stress.

**Keys and typing** go in backticks: `⌘K`, `claude --resume`.

**Only what's true.** Every fact comes from the code. Can't find it? Leave it out. No numbers that weren't measured. Say what doesn't work as plainly as what does.

**Next version.** Something the latest release doesn't have yet is followed by *(next version)*, in italics, just like that. It marks what the app could not do, never what only looks different now: a note at the top of every page says which version it shows. On a heading it covers the whole part. A page that's new from top to bottom has `next: true` at its top. The website turns these into a small label, and drops them all once `released` in `site/docs.json` is that version.

**Pictures.** Where one saves the reader three sentences: `![What it shows](../images/name.webp)`, on a line of its own. The words in the brackets are also printed under it. One per page is plenty, and many pages need none. Pictures come from the real app with made-up names, chats and pages in it: never a real person, account or site. Take them at 2x and save them as WebP, 1,800 pixels wide at most.

**A page** starts like this:

```
---
title: Private tabs
description: One sentence, under 150 characters, that says what you get.
---

One or two sentences that say what this is and why you'd want it. No heading above them.

## What you do
```

Then `##` parts, named by what the reader wants ("Mute a tab", not "Audio management"). Steps are numbered lists. Things to look up are tables. What it can't do goes at the end, under `## Good to know`. No summary at the end.

`docs/browser/private.md` is a good one to copy.

**Links** go to the file, `[Profiles](../browser/profiles.md)`, so they work on GitHub too. Each new page goes in `docs/pages.json`.

---
title: Fix a page and watch it change
nav: Fix a page
description: Put your site beside the chat, say what's wrong, and see the page change by itself each time your AI is done.
---

You're building a website, and something looks wrong. Keep the page beside the chat, tell your AI, and look at the result a moment later.

## What you need

- A project whose folder has the website in it. See [Projects](../window/projects.md).
- The website running on your Mac, if it needs a program for that. Not sure? Ask your AI: `Start this site and tell me its address.`

## Step 1: Put the page beside the chat

1. Open a chat in the project.
2. Press `⌃⌘2` for **Side by side**.
3. Press `⌘L` and type the address, like `localhost:3000`. Is the site just a file? Click its name in the chat. It opens as a page.
4. Click the link at the top, between the chat and the page. It says **Kept together. Open one, the other comes too.**

From now on, the page loads again each time your AI finishes. You don't press reload.

## Step 2: Say what's wrong

Write it the way you'd say it to a person:

- `The Buy button is too low. Put it beside the price.`
- `On a phone the menu covers the title.`
- `Nothing happens when I press Send. Open localhost:3000, try it, and read the console.`

In the last one, your AI opens the page in a tab of its own, clicks the button itself, and reads the errors.

### Show it a picture

Some things are easier to show. Hold Shift and Command, press 4, and draw a box around the part that's wrong. A small picture shows in the corner of your screen. Drop it in the message field and write what should change.

## Step 3: Point at the exact thing

If you know a little HTML, this saves your AI a search:

1. Click on the page and press `⇧⌘C`.
2. Click the part you mean. [The inspector](../browser/inspector.md) shows its code.
3. Copy its class or its text, and put it in your message.

You can also change a color or a size right there, to see how it looks before you ask for it. Reload, and your try is gone.

## Step 4: Look at it on a phone

1. Press `⌥⌘R`. The page shows as a phone, a tablet and a computer.
2. Pick **All at once** to see them together. Scroll one and the others follow.
3. Something's off? Tell your AI which screen: `On the phone, the 3 cards should be under each other.`
4. Press `⌥⌘R` to go back.

[Other screens](../browser/screens.md) has all the sizes.

## Step 5: Look at what it changed

Your AI's answer has a card with the files it touched. Click **See the changes** to read them line by line *(next version)*. If you don't like a change, say so: `Undo the change in menu.css, keep the rest.`

Happy with it? [Send it to GitHub](ship-a-change.md).

## Good to know

- Your AI sees its own tab, not yours. If the page looks different when you're signed in, tell it so. In the same profile, it's signed in too.
- Your AI doesn't see the other screens. Send it a picture.
- Two chats can work on two pages. Link each chat to its own page.
- If the page stays blank, look at the terminal where the site runs. Ask your AI: `The page is blank. Check why.`

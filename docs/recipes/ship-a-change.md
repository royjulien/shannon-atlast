---
title: Send a change to GitHub, start to finish
nav: Send a change to GitHub
description: Ask for a change, read it, name it, send it and merge it. From the first message to the main branch, without a terminal.
next: true
---

This goes through one small change, from asking for it to having it in the main version. The example adds a page for gift cards to a shop.

## What you need

- A project on GitHub, with its folder on your Mac. Don't have that yet? Ask your AI: `Put this project on GitHub, as a private repository.`
- `gh`, GitHub's own tool, signed in. The right panel tells you if something is missing, with a button to fix it. See [before the first time](../code/pull-requests.md#before-the-first-time).

## Step 1: Ask for the change

Open a chat in the project and type `Add a page where people can buy a gift card.`

When the circle in the sidebar turns blue, it's done.

## Step 2: Read what it did

1. Press `⌃⌘S`. The right panel opens, with every changed file under **Changed**.
2. Click the first one. Its changes show beside the chat: green lines are new, red lines are gone.
3. Click the arrows at the top for the next file.

Something you don't like? Say it in the chat, and look at the file change.

![Read it before you send it](../images/changes.webp)

## Step 3: Try it

Reading isn't enough. Use it once: open the page, click the buttons. You can also ask: `Run the tests, then open the page and buy a gift card with the test card.`

[Fix a page](fix-a-page.md) shows how to keep the page beside the chat.

## Step 4: Send it

1. Look at the boxes in front of the files. Untick what doesn't belong in this change.
2. Under **Name these changes**, say what you did: `Add a page for gift cards`.
3. Press **Add a description** and say why. Or press **Write it for me** and let Claude do it.
4. Press **Create pull request**.

Shannon makes a branch, saves the files in a commit, sends them, and opens the pull request. You see each step get its check mark. Your main branch isn't touched.

## Step 5: Wait for the tests

The panel now shows your pull request. **Tests are running** means GitHub is checking it. Go do something else.

- **Tests failed**: press the button that asks your AI to fix it. When it's done, press the button to add the fix to the same pull request.
- **Someone asked for changes**: the same. Your AI reads what they wrote.

## Step 6: Merge it

1. When the panel says **Nothing left to do.**, press the merge button.
2. Say yes.
3. Press the button that goes back to the main branch. Your Mac gets the newest version, and you're ready for the next change.

## Good to know

- One change, one pull request. Small ones are easier to read, and easier to take back.
- You can leave in the middle. The pull request stays, and the panel finds it again when you're back.
- Working alone? It's still worth it. You get a list of what you changed and why, and the tests run before it counts.
- [Send your changes](../code/pull-requests.md) has every button and message.

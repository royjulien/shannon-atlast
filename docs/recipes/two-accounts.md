---
title: Use 2 accounts of the same site at once
nav: 2 accounts at once
description: Two AIs on the same website at the same time, each signed in as somebody else. Set it up once, in about 5 minutes.
---

You have 2 stores, 2 inboxes or 2 clients on the same site. Most browsers let you be one of them at a time, and an AI picks the wrong one sooner or later. Here each account gets a place of its own.

This page uses 2 stores called Shop and Harbor Café. Any site works.

## What you need

- 2 accounts on the same site.
- A folder on your Mac for each one. An empty folder is fine.
- Claude, ChatGPT or Grok. Gemini can't use the browser yet.

## Step 1: Make a profile for each account

1. Click the round picture at the start of the tab row.
2. Click **New profile**. Name it `Shop`, pick a color, and click **Create profile**.
3. Open the site and sign in with the first account.
4. Do it again: make a profile called `Harbor Café`, and sign in there with the second account.

Do you use Chrome with a profile for each account? Then [bring them over](../browser/bring-chrome-or-safari.md) instead. They come signed in.

## Step 2: Make a project for each profile

A new project takes the profile your window is in. So switch first.

1. Click the round picture and pick `Shop`.
2. Click **New project** in the sidebar and choose its folder.
3. Check that **Signed in as** says Shop. Click **Save**.
4. Switch to `Harbor Café`, and make its project the same way.

This is the part that counts. From now on, every chat in a project is signed in as that profile, and you never have to say which account.

## Step 3: Give both a job

1. Point at `Shop` in the sidebar and click `+`.
2. Type a job, like `Open the store admin and list the orders from yesterday that haven't been sent.` Press `Return`.
3. Do the same in `Harbor Café`. Don't wait for the first one.

Both circles in the sidebar are orange. Both AIs are on the same site, at the same moment, as 2 different people.

A window shows the projects of its own profile, and those with a chat in it. If one project isn't there, switch profile, or press `⌘K` and type its name.

## Check that it's right

Do this once, so you can trust it:

- Ask in each chat: `Which account are you signed in to on that site?`
- Or look for yourself. Press `⇧⌘K` to go to the tab where an AI works. The round picture shows whose tab it is.

## See both at once

Turn on **Each profile in its own window** in **Settings › General**. Then put the windows side by side, one for each account.

## If something goes wrong

| What you see | Why, and what to do |
| --- | --- |
| Your AI asks which profile to use | The project has none yet. Click the right one. It's asked only once |
| It asks to use the other profile too | The job made it think it needs both. Press **Don’t allow** if it doesn't |
| It's in the wrong account | You signed in to the wrong account inside that profile. Sign out there, and sign in as the right one |
| The site signed you out | Your AI asks you to sign in. Press **Show the page**, sign in, and it goes on |

## Good to know

- 2 is not the limit. Make as many profiles and projects as you have accounts.
- 2 chats in the same project share one account, and work in tabs of their own.
- Keep your bank in a profile that no project uses.
- [The right account](../web-for-ai/right-account.md) explains the rules behind this.

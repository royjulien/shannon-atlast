---
title: The right account
description: Each project browses as one profile, so your AI is always signed in as the right person. How to set it, see it and change it.
---

An AI that opens the wrong account is why Shannon Atlast exists. In Shannon, each project has one browser profile, and your AI always works in that one.

## The trouble it fixes

Say you have 2 clients, and an account for each on the same site. In most browsers, your AI gets whichever account happens to be signed in. You may find out after it changed the wrong shop.

In Shannon, a profile is a browser of its own: its own sign-ins, history, saved passwords and tabs. You tie a project to a profile once. After that, every chat in that project opens the web signed in as that profile, whatever you have on your screen.

If you have no profiles yet, make them first: see [Profiles](../browser/profiles.md).

## Set it the first time

There are 2 ways, and both happen by themselves.

- You make a project. It gets the profile of the window you made it in.
- The project has no profile yet. The first time your AI opens a web page, a question comes up above the message field: "Which browser profile should this project use?" Click one. Shannon remembers it for the project.

If you press **Not now**, no page opens. If you only have 1 profile, Shannon uses it and doesn't ask.

A chat that isn't in a project asks the same question. The answer then counts for that chat only.

## See which one is in use

- The profile picture at the start of your tab row always shows the profile of the page in front of you. When you watch your AI's tab, the window changes to its profile.
- An orange dot on that picture means an AI has tabs in another profile. Open the profile menu to see which.
- To see it for a project, right-click the project, pick **Edit Project…**, and look at **Signed in as**.
- Your AI is told which profile a tab uses each time it opens one. You can ask it.

## Change it

For the whole project:

1. Right-click the project in the sidebar.
2. Open **Browser Profile**.
3. Pick a profile. Or pick **Ask When Claude Needs the Browser** to be asked next time.

The same choice is in **Edit Project…**, under **Signed in as**.

For 1 chat only, open the dots menu at the top of the chat and pick a profile under **Browser Profile**. The rest of the project keeps its own.

Tabs that are already open keep the account they were opened with. The new profile counts from the next tab.

![Signed in as: the profile this project uses](../images/project.webp)

## Use 2 accounts of the same site at once

Tie each project to its own profile. Then ask for work in both.

Each AI opens the site in its own tabs, with its own sign-in. The site sees 2 different people on 2 different browsers. Nobody has to sign out, and you can use a third account yourself at the same time.

[Use 2 accounts of the same site at once](../recipes/two-accounts.md) goes through it step by step.

## When your AI wants another profile

Your AI can ask to use another of your profiles, if the job needs it. It can't just switch. You get a question like "Let Claude use “Work” too?" with these answers:

| Answer | What happens |
| --- | --- |
| **Allow for this session** | It can use that profile in this chat, too |
| "Always allow for" the project | Every chat in this project can, from now on |
| **Don’t allow** | It stays in the project's profile, and is told not to ask again |

Only a click answers this question. Something you type, or your AI types, never counts as a yes.

To take a yes back, open **Edit Project…**. Under **Signed in as**, each extra profile has a line with a ×. Click it.

## Good to know

- Your AI sees the names of all your profiles, so it can ask for the right one. It can't see what's in them.
- If you delete the profile a project uses, your AI asks again the next time it needs the web.
- If 2 chats of a project ask for the profile at the same moment, 1 answer is enough for both.
- An AI outside Shannon follows the same rule when it works in the folder of one of your projects: see [Let other apps use the browser](other-apps.md).
- Keep your bank, your main email and other important accounts in a profile no project uses. Your AI can't open it then, unless it asks and you say yes.

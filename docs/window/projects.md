---
title: Projects
description: A folder with its chats, its browser account and its AI. How to make one, change it, add start buttons and remove it.
---

A project is a folder on your Mac, with everything that goes with it: its chats, the browser profile it uses, and the AI it starts. Set it once, and every new chat in it starts the right way.

It doesn't have to be code. A folder with your invoices or your next trip works just as well.

## Make a project

1. Click **New project** in the sidebar. Or press `⌘K` and type `new project`.
2. Pick a folder and click **Choose**. The chats of this project start there, and your AI works with the files in it.
3. The project's settings open. Its name comes from the folder, and **Signed in as** is the profile you're in. Change what you like.
4. Click **Save**.

The project is in the sidebar. Point at its name and click `+` to start a chat in it.

![A project's settings](../images/project.webp)

## Change its settings

Right-click the project and pick **Edit Project…**. Nothing changes until you click **Save**. **Cancel** or Esc leaves it as it was.

| Setting | What it does |
| --- | --- |
| **Name** | What the sidebar shows |
| **Folder** | Where its chats start. **Choose…** picks another one |
| **Signed in as** | The [browser profile](../browser/profiles.md) its AIs use on websites. With **Ask the first time**, you're asked when an AI first opens a page, and your answer is kept |
| **New sessions** | The AI its `+` starts. **As in Settings** follows the choice in **Settings › AI** |
| **Color** | The color of its tile when the sidebar is folded |
| **Start buttons** | Your own ways to start a chat. See below |

An AI must ask you before it uses another profile. When you say yes for good, that profile shows up under **Signed in as** with the word "too". Click its × to take the yes back.

[The right account](../web-for-ai/right-account.md) explains how this keeps your accounts apart.

## Add a start button

A start button opens a chat or a terminal just the way you want it, in one click. For example: run `npm run dev`, or start Claude after `nvm use 20`.

1. Open **Edit Project…** and click **Add one** beside **Start buttons**.
2. Give it a name.
3. Pick an AI, or **No AI, Only the Command**.
4. Type a command. With an AI, the command runs first and the AI starts once it worked. You can leave it empty. Without an AI, it's all the button does.
5. Click **Done**, then **Save**.

You find your buttons in the project's right-click menu, and by right-clicking its `+`.

The dots beside a button have **Change…**, **Move Up**, **Move Down** and **Remove**. A button with no AI and no command is dropped when you save.

If a project starts with Claude, its first Claude button also decides how the `+` starts it. So a button with Claude and `nvm use 20` makes every new chat run that first.

## Start something in a project

| You want | Do this |
| --- | --- |
| A chat with its usual AI | Click its `+` |
| A chat with another AI | Right-click its `+` and pick, for example, **New Session with ChatGPT** |
| A terminal in its folder | Right-click its `+` and pick **New Terminal** |
| A chat from before | Right-click its `+` and pick **Earlier Sessions…** *(next version)* |
| Its folder in Finder | Right-click the project and pick **Show in Finder** |

## Put projects in order

Drag a project by its name to another place in the sidebar. Or right-click it and pick **Move Up** or **Move Down**. The order is the same in every window.

Click a project's name to fold it, and again to open it.

To put a chat in another project, drag it there. Or right-click the chat and pick **Move to Project**.

## Remove a project

Right-click it and pick **Delete Project…**, then **Delete project**.

Only the project goes. Its chats stay open, under **Other sessions**. Your files aren't touched. Its start buttons are gone.

## Good to know

- A window lists the projects of its own browser profile, those with no profile yet, and those with a chat in that window. So if you give a project another profile, and it has no chat open, it leaves this window's sidebar when you save. It isn't lost. Switch the window to that profile and it's there.
- A new project belongs to the profile the window is in when you make it. Switch profile first to get the right one.
- Did you move or rename the folder? Its name shows in red in the settings, and the next new chat asks where it is now.
- Changing **Folder** or **New sessions** counts for new chats. Chats that are open stay where they are.
- One folder can have two projects, for example one for each account.
- There's no place for notes in a project. Put them in a file in its folder, and your AI can read them too.

---
title: Run a command for your AI
description: When your AI gives you a command, one click runs it and tells your AI how it went.
---

Your AI sometimes says "run this in your terminal". You don't have to copy anything. Click **Run in terminal**, and your AI hears how it went. This works with Claude, Codex, Grok and Antigravity.

![The command runs under the chat](../images/run.webp)

## Run it

1. Click **Run in terminal** at the top of the command.
2. A terminal opens under the chat, in the same folder. The command runs there.
3. When it ends, Shannon sends the result to your AI. You do nothing.
4. If it worked, the terminal closes by itself.

A short command inside a sentence has a small **Run** next to it. It does the same.

You can go on typing in the chat while it runs. To run it a second time, click **Run again**.

## What you see on the command

| It says | What it means |
| --- | --- |
| Running 0:12 | It has been at work for 12 seconds |
| **Worked** | It ended well. Your AI knows |
| **Failed. Claude knows** | It ended with an error, or you stopped it. Your AI got the output |
| **Still running** | You told your AI how it's going, and it goes on |

In a chat with another AI, it has that AI's name.

## When the command starts an AI

Some commands open Claude, Codex or another AI that waits for you to write. That doesn't end by itself, so it becomes a chat of its own, right after this one in the sidebar, and the terminal under the chat closes. The command then says **Opened as its own chat**. Click **Show** to go there. If you were typing in the terminal, you go there right away.

## What your AI gets

One message, sent for you, with:

- the command,
- if it worked, and how long it took,
- the last 40 lines it printed,
- where the whole text is kept on your Mac.

If it failed, the message also asks for a fixed command. If you stopped it, it asks what to do next. In the chat it shows as a small card. Click it to see more lines.

## When the command asks you something

Some commands want a password, or a yes or no. The question shows in the terminal under the chat.

1. Click in that terminal.
2. Type your answer and press `⏎`. When you type a password, nothing shows. That's normal.

If your AI starts the command with `!`, it expects a question. Then the keyboard goes to the terminal right away.

Your AI gets only what the terminal shows. As long as your password doesn't show, it isn't sent.

## A command that never ends

A website you're building, or a tool that waits for changes, runs until you stop it. Your AI would wait forever.

Click **Tell Claude now**. Your AI gets what it printed so far, and the command goes on.

To stop it, click in the terminal, then hold Control and press C. Your AI is told that it stopped before the end.

## Which terminal it uses

Shannon uses the terminal from the last time, or another one in the same chat that has nothing to do. If there's none, it opens one.

- A terminal Shannon opened closes about 2 seconds after a command worked. It stays open if the command failed, so you can look.
- A terminal you opened yourself stays open.
- It's your own shell. If one command changes the folder, the next one runs there, as long as the terminal stays open.

To make it taller or shorter, drag its edge. For next time, use **Settings › Chat** and **Height of the lower pane**.

## Good to know

- The button shows on blocks marked as shell commands, and on short blocks that look like one. If it's missing, copy the command and paste it in a terminal: `⌥⌘T` opens one.
- The `$` at the start of a command is left out for you.
- A command with hidden characters in it gets no button, because it could do something else than what you read.
- Read the command first. It runs as you, with everything you're allowed to do.
- Shannon keeps the text of the last 50 runs on your Mac.
- Your Mac stays awake until the command ends. See [Long tasks](long-tasks.md).
- Most of the time your AI runs commands by itself and only asks you first. That's something else: see [When your AI asks you something](questions.md).

---
title: Change how it looks
description: Light or dark, bigger or smaller text, colors, three browser styles, and a terminal that looks like yours.
---

Most of this is in **Settings › Appearance**. A change shows right away, so you can try things and go back.

## Light or dark

Beside **Light or dark**, pick one:

- **Like my Mac** changes when your Mac does.
- **Light** or **Dark** stays that way.

In a hurry? Press `⌘K`, type `dark` or `light`, and press Return. *(next version)*

This is for Shannon itself. A website decides on its own how it looks.

![Shannon in light](../images/light.webp)

## Make things bigger or smaller

Press `⌘+` for bigger, `⌘-` for smaller, and `⌘0` for the usual size. What changes depends on where you are:

| Where you are | What changes |
| --- | --- |
| Your pointer is on the sidebar | Its text, icons and rows, from 80% to 160% |
| Your pointer is on the row of web tabs | The tabs. They grow only a little, so the window's buttons still fit |
| Anywhere else, and you used a web page last | The page |
| Anywhere else, and you used a chat or a terminal last | The text of all chats and terminals |

Each size is kept on its own. The chat's is also in **Settings › Appearance**, beside **Text size**, with **Reset** to go back.

To fit more chats in the sidebar without smaller text elsewhere, turn on **Smaller rows**.

## Pick a color

Beside **Color of switches and what's picked** is a row of colors: Plain, Blue, Green, Teal, Purple, Pink and Yellow. It colors the switches in Settings and the cursor where you type. Plain is black in light mode and white in dark mode.

It doesn't touch the circles beside your chats. Their colors always mean the same thing. See [Sessions](sessions.md#read-the-circle).

Projects, groups and browser profiles have colors of their own. You pick those where you edit them.

## Pick a browser style

Under **Browser style** are three small drawings. They change where the web tabs and the address go. Click one to try it.

| Style | Web tabs | Address | Good if |
| --- | --- | --- | --- |
| **Cards** | At the top of the window | On the page's card | You like everything in its own box |
| **Safari-like** | On the page | At the top of the window | You come from Safari. In the Web view, the page runs on under the sidebar |
| **Chrome-like** | At the very top | In one bar under the tabs, over the whole window | You come from Chrome. There are no gaps |

A new Shannon starts with **Cards**.

![The top of the window in Cards, Safari-like and Chrome-like](../images/browser-styles.webp)

## Where things go

- **On the left**: turn it off and your chats sit in a row at the top, with no sidebar.
- **Chat on a page**: where the message field goes when a page has the window to itself. **Floating**, **Below** or **Hidden**. See [the 4 views](views.md#web-with-the-chat-on-the-page).

## Make the terminal look like yours

Shannon's terminal has its own colors, made to read well in light and in dark. If you spent time on your colors in the Mac's Terminal app, Shannon can use those.

1. In Terminal, make the look you want the default one. Shannon uses the default.
2. In a terminal, type this and press Return:

   ```
   defaults write com.julienroy.shannon useTerminalAppProfile -bool true
   ```

3. Quit Shannon and open it again.

You get its font, its colors, how see-through it is, and whether the Option key is the Meta key. The shape of the cursor stays Shannon's.

To go back, type the same line with `false`, then quit and reopen.

## Good to know

- These choices are for all your windows. You can't have one window light and another dark.
- You can't pick another font for the chat.
- The colors of the circles can't be changed.

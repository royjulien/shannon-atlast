---
title: Camera, microphone and location
description: What a site has to ask you for, how to answer, and what happens with passkeys, pop-ups and unsafe pages.
---

A site can't listen, watch or know where you are until you say yes. Shannon asks you once for each site.

## Answer a site that asks

A card comes up at the top right of the page: the site wants to use your microphone, your camera, both, or your location.

| Click | What happens |
| --- | --- |
| **Allow** | The site can use it, and Shannon doesn't ask again for this site |
| **Don’t allow** | The site can't use it. It's told no each time, until you quit Shannon |

Said no by mistake? Quit Shannon, open it again, and go back to the site. It can ask again.

Your answer counts for one [profile](profiles.md). In another profile, the site asks again. In a [private window](private.md), your answer is forgotten when you close it.

![The site waits for your answer](../images/asks.webp)

## Let your Mac say yes too

The first time, macOS asks as well: it wants to know if Shannon may use the microphone at all. Say yes to both.

If you once said no to macOS, no site in Shannon can use it, whatever you click. Go to **Settings › Permissions** and turn on what you need: **Microphone**, **Camera**, **Location**, or **Screen** to share your screen in a call.

## Use a password when a site wants a passkey

Passkeys don't work in Shannon yet. Apple has to give each browser its permission first.

Most sites see that, and ask for your password instead. If you click a passkey button anyway, a card says so. Then you can:

- pick another way on the page, like your password or a code
- click **Open in Safari** and do that step there. You'll be signed in in Safari, not in Shannon

## Answer a site's own message

Some pages stop you with a question of their own. It shows in the middle of the window, with the site's name on top, like "example.com says". That way you know the site is talking, not Shannon.

If a page keeps doing it, its third message has one more button: **Stop Its Messages**. The page then stays quiet until you leave it or load it again.

## Know what happens by itself

| The site wants to | What Shannon does |
| --- | --- |
| Open a small window, to sign in or pay | It opens over yours, with the site's name on top |
| Open a new tab | It opens next to this one. If you didn't click for it, it opens behind, and 3 at most |
| Get a file from you | Your Mac's window for picking files opens. The site sees only what you pick |
| Save a file | It goes to your [Downloads](basics.md#find-a-download) without asking |
| Send you notifications | It can't |

## When a page isn't safe

If a site can't prove it's the real one, the page doesn't open. You see why, and **Try again**. There's no button to go in anyway.

A lock beside the address means the page is encrypted: nobody on the way can read it. No lock, and somebody could. Don't type a password there. Shannon never fills in a card on such a page.

## Forget what a site kept

You can clear a whole profile, not one site. Go to **Settings › Privacy**, choose the profile, turn on **Cookies** and **Saved pictures and files**, and click **Clear**. You'll have to sign in again on most sites.

This doesn't change what sites may use. A yes to the camera stays.

## Good to know

- In your AI's tabs, a site asks each time, even if you said yes to it in your own.
- There's no list of the sites you said yes to, and no way to take back one yes. To stop them all, turn off Shannon's microphone, camera or location in your Mac's System Settings, under Privacy & Security.
- All pages on your own Mac, like `localhost:3000`, count as one site. Say yes once and it holds for every port.
- A link for another app, like an email address or a Zoom call, isn't passed on to that app. Copy the email address, or join the call in the browser.

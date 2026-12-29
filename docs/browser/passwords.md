---
title: Passwords, cards and forms
description: Shannon keeps your passwords and cards in your Mac's keychain, fills them in for you, and never shows them to your AI.
---

Sign in once, and Shannon offers to remember it. Next time, you pick your name from a list and show it's you. Your AI has no way to read what's kept.

## Save a password

Sign in to a site the way you always do. If it worked, a card comes up at the top right of the page and asks to keep the password.

| Click | What happens |
| --- | --- |
| **Keep it** | It's saved in this [profile](profiles.md). You can fix the user name first |
| **Never here** | Shannon stops asking on this site |
| The `×` | Not this time. It asks again next time |

Changed your password on a site? The card offers to **Update** the one you have.

## Fill one in

1. Click the user name or password field. Your accounts for that site show under it.
2. Pick one. With many, type a few letters, or use the arrow keys and `Return`.
3. Use Touch ID, or type your Mac password.

What you saved on one part of a site is offered on all of it: `accounts.google.com` and `mail.google.com` are one site. Pages that only share an ending, like 2 people's pages at `github.io`, each have their own, and so do 2 addresses like `192.168.0.1`.

A password you saved on an encrypted page, one with a lock beside its address, isn't offered on a page without the lock.

The list stays under the field, and you scroll through it. Each account is in it once. On a page that asks only for the password, the account the page names is first.

The list has only this [profile](profiles.md)'s accounts. If a password is in Chrome and not in Shannon yet, it's in the list too. That works in a profile you [brought over from Chrome](bring-chrome-or-safari.md).

## See, copy or delete one

Go to **Settings › Passwords**. Choose a profile at the top, and search if the list is long.

- Click the eye to see a password (**Show the password**), or the button beside it to copy it (**Copy the password**). Your Mac checks it's you, then doesn't ask again for a minute.
- Click the bin to delete one.
- **Never kept for** lists the sites you said never to. **Ask again** takes a site off the list.
- **From another browser** brings passwords in. See [Bring only passwords](bring-chrome-or-safari.md#bring-only-passwords).

## Pay with a saved card

Click a card field on a payment page. Pick the card, then use Touch ID. Shannon fills in the number, the date and the name. You type the code on the back yourself, because Shannon never keeps it.

When you pay with a card Shannon doesn't have, it offers to keep it. The offer comes up at the top right of the page once you've paid, as it does for a password. If the page didn't say the date or the name, you can add them there. Paid with a new date on a card you have? It offers to **Update** it. In your AI's own tabs, it offers to keep a card you typed there yourself, not one your AI typed. Nothing is offered in a private window.

Cards come over with Chrome. You can also type one in:

1. Go to **Settings › Cards** and choose the profile.
2. Click **Add a card**.
3. Fill in the number, the date it ends and the name on it. You can also give it a name of your own.
4. Click **Add card**.

To change a card, delete it and add it again.

**Never kept for** lists the sites where you clicked **Never here**. **Ask again** takes a site off the list.

## Fill in forms faster

Shannon remembers what you type in forms: your name, your address, an order number. Click a field with the same name, on this site or another, and the last things you typed there show up.

- A word you typed as `Vichy` and as `VICHY` is one line.
- Click the `×` beside a line to forget it.
- **Settings › Form entries** has them all. Search them, forget one, or click **Forget all**.

It fills one field at a time, not a whole address at once. It never keeps passwords, card numbers or codes here. It keeps nothing you type in a [private window](private.md).

## What your AI can see

Your AI can't list, read or ask for a saved password or card. In its own tabs, you can fill in a sign-in yourself while it waits for you. If a password is still in the field when it goes on, Shannon empties the field first. If your AI ran a program in the page, you load the page again before Shannon fills anything in. More in [Signing in for your AI](../web-for-ai/signing-in.md).

## Good to know

- Everything is in your Mac's keychain, on this Mac only. It doesn't sync to your phone or another Mac.
- Shannon doesn't make up strong passwords for you.
- It doesn't make 2-step codes. Copy the code from your code app, or type it. A code that comes by text message is offered by your Mac.
- You can't type a new password into the list yourself. Sign in on the site and keep it from there.
- 1Password, Bitwarden and other extensions can't run here. Copy from their app, or bring your passwords over from a file.
- Shannon can't fill from Apple's Passwords app. When it has nothing for a site, **Open Passwords…** in the list opens that app so you can copy from it.
- [Passkeys don't work yet](site-permissions.md#use-a-password-when-a-site-wants-a-passkey).

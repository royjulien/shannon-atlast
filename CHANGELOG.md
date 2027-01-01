# Changelog

## 0.2.63

Better:

- A chat only shows its own questions. What a chat in another profile, or another one in the same window, needs from you no longer comes up over the message field as if it belonged there.
- Rest the pointer on another profile's picture, in the sidebar or the top row: what its chats ask opens beside it, as under the circle at the top of your Mac. Answer there and stay in your chat. A click on the picture still takes you to that profile.
- That picture pulses softly until you've looked at a new question.

On the iPhone (version 1.0, build 9):

- **All chats** shows which chats are linked, as the sidebar on your Mac: under the one they help, joined by a line. Press the arrow to fold them.
- A video a chat links to plays in the app, with sound. Before, it said the page didn't open.
- A file the chat names opens wherever it is on your Mac, not only when it's in the chat's folder. Files with a space in their name open too.
- With **Ask for Face ID** on, the app opens with Shannon's circle drawing itself. It was a plain gray ring.

## 0.2.62

New:

- **Antigravity**, Google's AI, in **Settings › AI**: **Install**, then **Sign in** with your Google account, without a terminal. Its chats work like the others: pick the model and the effort, see what it changes, say yes or no to a command, link it with another AI, ask it with `@Antigravity`, and it can use Shannon's browser.
- It takes the place of Gemini there, since Google no longer lets personal accounts use Gemini CLI. If you use Gemini with a key or a work license, it stays in the list.
- The first time Antigravity starts, Shannon shows you what Google asks: its warning, whether it may use your chats, and whether you trust the folder. Nothing is picked for you.
- **Settings › Sound**: pick the sound you hear when a chat is done or needs you. There are 21, from a small bell to two soft taps on a drum. Click one to hear it and use it. Nothing changes until you pick: the two notes stay, and the sound is off until you turn it on.

Fixed:

- A click on a notification, or on a chat under the circle at the top of your Mac, takes you to the chat when it's in another profile. It showed the profile and stayed on the chat you had open there.
- While Codex, Grok or Gemini waits for your answer, its chat no longer says how long the work "took", as if it were done.

## 0.2.61

New:

- **Linked chats**: your AIs can ask each other for help. Type `@Codex` and your question in a Claude chat, or say "ask Codex to check this". The other AI answers in a chat of its own, and you see the messages in both. **Link a chat** at the top of a chat links one that's already open.
- In the sidebar, linked chats sit under the first one, joined by a line, each with its own circle. The small arrow folds them.
- You stay in charge: only you can say yes when an AI wants to do something, you're asked before one AI writes to another for the first time, and after 6 messages between them Shannon asks if they should go on.

## 0.2.60

- ChatGPT is called **Codex** everywhere in Shannon, as OpenAI calls the app that runs in your chats. Nothing else changes: you still sign in with your ChatGPT plan, and your chats stay where they are. Search finds them by either name.

## 0.2.59

For the iPhone app:

- The time beside a chat is when something was last said in it. After Shannon opened again, every chat said the same few minutes, and the cards were out of order.
- The end of a chat shows what its last answer made. Pages and designs from earlier answers stayed there under everything that came after. They're in the Library.
- With the next version of the iPhone app: paste a picture or a screenshot into a message, in a chat, on a card, in a new chat and in Design.

## 0.2.58

New:

- Shannon has a circle at the top of your Mac, beside the clock. It shows how all your chats are doing, in every app and every profile: orange with how many work, yellow with the question when one needs you, blue with how the answer starts when one is done. Click it and answer right there. You stay in the app you're in.
- The circle has the picture of the profile a chat is in, when it's not the one you're in. Its list has all your chats, under their profile. In a window that fills the screen, the circle is in the window's top row.
- **Other profiles** at the foot of the sidebar: each profile you have open, and whether it needs you, is done or works.
- A command your AI left running that has done nothing for 30 minutes: Shannon asks **This looks stuck. Stop it?** It could stay there for days, and keep your Mac awake. You can also stop any command from the list in its chat, and that list now has the commands of Claude's helpers too.

New, with the next version of the iPhone app:

- Your chats one at a time: a card says what the chat last told you and what it asks, with the answers at its foot. Swipe for the next one. **All chats** is still the list you know.
- The same small circle as on your Mac, at the top of the app. Press it to see what needs you, and answer there.
- A notification says which chat needs you and what it asks. Hold it to answer. The words are locked with the key only your iPhone and your Mac have.
- The Dynamic Island and the Lock Screen show how many chats need you or work, with the question and its answers.

Better:

- One thing tells you, not three. The bell with your last 10, the card at the foot of the sidebar and the Mac notification are gone. You get a Mac notification only while the circle can't be seen, as when another app fills the screen.
- A command that looks stuck no longer keeps your Mac awake.

## 0.2.57

New:

- A Gemini chat that asks how to sign in now has a card for it: paste a key, or sign in with a work account. When Google turns down your account, the card says why (Google no longer takes personal accounts in Gemini CLI) and what to do instead. The chat then starts again with the key.
- ChatGPT and Grok chats list the files they changed, as Claude's do, with **See the changes**. Before they change a file, you see the lines you're saying yes to.

Better:

- **See the changes** puts the changes next to the chat, also in a smaller window. The right panel makes room, and is back when you close them. It's on the card for a single file too.

Fixed:

- A page an AI opened, like a sign-in, could bring Shannon to the front while you were working in another app. The page now waits in Shannon, and you stay where you are. Shannon also no longer jumps to the front when it finishes starting.
- ChatGPT's sign-in question showed pieces of its logo in the sidebar and in notifications. They now show the question, and each answer comes with its explanation.
- When a chat got wider or narrower, your message could end up on top of the answer.
- The button for the terminal said "Claude Code" in every chat. It now names the AI you're with.

## 0.2.56

New, with the next version of the iPhone app:

- The chats on your iPhone look like the sidebar on your Mac: light or dark, the size of the text and rows, groups, pins, what's folded, and which AI a chat runs on.
- A page you open on your iPhone is signed in as on your Mac, in the chat's browser profile. Your Mac gives your phone the sign-ins of that one site, locked with the key only the two have. **Settings › iPhone › Sign in to sites on your phone** turns it off.

## 0.2.55

New:

- Ready for the iPhone app to open pages: press a link in a chat, a page or a design, and it opens in the app. Your Mac can open it for you, with your sign-ins, and send your phone a picture you can scroll and press things in. That also works for a page that runs on your Mac and for a file a chat wrote.

Fixed:

- A long ChatGPT task that told you something along the way was then called done at every pause, with a notification each time, while it was still working. You now hear it once, when it's really done.
- Gemini didn't start with an API key when Shannon had installed it: the terminal said "No such file or directory". ChatGPT, installed by Shannon and used with a key, had the same problem. Gemini also no longer asks how to sign in when you gave Shannon a key.
- The sound of a page that makes its own, like a chess board, could stop for good after hours on a busy Mac. Shannon now renews that page's sound from time to time, between two sounds.

## 0.2.54

New:

- An AI's tabs show which AI it is: its logo is in the circle, in the tab row and at the bottom of the page. The words say its name too ("ChatGPT is using 3 tabs"), also when it asks which profile to use. They always said Claude before.

Better:

- An AI with many tabs open leaves more of your Mac free. Only the tabs it's using run at full speed. One it hasn't touched for 3 minutes slows down, until the AI goes back to it. Before, all of them ran at full speed until it was done.

## 0.2.53

Fixed:

- A profile's new window came with a session named "~" that you never started. It now opens on its web tabs, with no session until you start one. The same goes for a window Shannon opens for a link, a web tab, a new session or the settings. A "~" you already have can be closed.
- The `+` on a group of chats opened a plain terminal, where you had to type `claude` yourself. It now starts a chat with the project's AI, as the project's own `+` does.

## 0.2.52

Fixed:

- With **Each profile in its own window** on, opening a profile you just brought over from Chrome, or just made, took over the window you were in: its chats and projects seemed to belong to the new profile, and its web tabs were gone from sight. The new profile now gets its own window, and yours stays as it was. The same goes for a page a chat opens in another profile, and for an AI's tab you go to or take over.
- If it happened to you, nothing is lost. In that window, click the round profile picture, rest the pointer on the profile it was in, click the 3 dots and pick **Open in This Window**. That now also works when another window is on the same profile.

## 0.2.51

Fixed:

- A new chat shows its model and effort from the start, not only after the first answer. Also after `/clear`, and when you change them in the terminal before you write anything.
- A new ChatGPT, Grok or Gemini chat started with a model of your choice said your default one until its first answer.

## 0.2.50

Fixed:

- What you type in the address bar or a new tab goes to a Google search unless it's a website, like in Chrome. Words with a dot in them, like `node.js`, or an email address were taken for a site and led nowhere.
- A search with a plus in it, like `c++`, keeps its plus.
- A question from an AI didn't show in Chat when you had scrolled up in its terminal: an old piece of the terminal stood there instead, as "Claude shows this".
- A command that's long shows whole in Claude's question, also when it didn't fit in the terminal. And so does what Claude says about it: why it asks, and how long it waits for you.
- A long question from Claude could show with a bar in front, words stuck together and answers missing, on the Mac and on the iPhone. If its answers began with yes and no, only its last line was there.

## 0.2.49

New:

- **Shannon on your iPhone.** Read your chats, answer them and start new ones from anywhere, while the work goes on on your Mac. Also your library, videos, designs and schedules. It talks to your Mac over your Wi-Fi, or through your own iCloud, locked with a key only the two have. No account and no server of ours. The app is with Apple for its check: once it's in the App Store, Settings on your Mac get an **iPhone** page by themselves.
- Hide a schedule from the sidebar: right-click it there or under **Scheduled**. It still runs, no longer turns its project blue, and comes up when it needs you.

Changed:

- **Run in terminal** is only on what is a command. A title or a post to copy is shown as words, and long lines wrap.
- `Esc` in a chat also stops what its AI is doing in the browser.

Fixed:

- An AI's tabs could stay orange after it was done, and its chat at work on nothing.
- Two messages with pictures sent one after the other could end up as one.

## 0.2.48

Changed:

- The shield is in the address bar of every site now, also where Shannon leaves ads alone, like Microsoft, Google or YouTube. A line through it means ads aren't blocked. Click it to change that for this site and no other, even with **Block ads and trackers** off.
- The ad blocker no longer stops the companies that banks, shops and sign-in pages use to tell you from a thief. Without them, a site could take you for one.
- TikTok is left alone unless you click its shield.

Fixed:

- Sites could tell that a page was shown inside an app. Some don't let you sign in there.

## 0.2.47

Fixed:

- A page that makes its own sounds, like a chess board or a game, could go silent after about 10 minutes, or when you came back to its tab. An earlier fix of ours, in 0.2.41, caused it.
- With more tabs than fit in the row, the tab you're on could be cut off at the end, its close button too.
- The **+** after your tabs is as far from the last tab as from the bar below, at every zoom.

## 0.2.46

A security update. Shannon now takes what comes from others as just that: a web page, a project you downloaded, a link or a command in a chat.

When your AI is on the web:

- While you sign in on one of its tabs, it can't look at that tab or do anything in it, also when the site asks for your email, password and code on pages of their own. It goes on once you're through, or press **Done**.
- A window that opens while you sign in there, like "Sign in with Google", now shows right away. It used to open out of sight.
- Shannon fills a saved password or card only when you click or type yourself, never because a page pretends you did. If your AI ran a program in the page, the menu says **Reload the page to fill in** first.
- It asks you before it opens a file from your Mac that isn't in its project, and a page of its project can't show pictures from elsewhere on your Mac.
- A site in its tabs asks each time for your camera, microphone or location, even if you said yes to it in your own.
- **Pause** also stops a program it's running in a page, and **Go on** stays there for as long as it's paused, also after its answer has ended.
- A program it writes can't freeze Shannon any more, or fill your Mac's memory.

On web pages:

- A page can open 3 new tabs by itself at most, and they stay behind. The ones you click for open in front, as before.
- A page that keeps showing messages can be told to stop: **Stop Its Messages**, from the third one.
- The address shown is always the one of the page you see, not of one that's still loading.
- A password saved on an encrypted page isn't offered on one that isn't.

In chats, terminals and projects:

- Opening an app, or a file that can run a program, asks you first. So does a link in a chat that opens another app.
- A command with hidden characters in it has no **Run** button.
- Text that arrives in a terminal, from another computer for example, can't ask for what you copied.
- Showing what changed in a project never starts the project's own programs.

Faster:

- With many chats open, Shannon does much less in the background. With 24 quiet chats, it used about half the processor time, and the part that draws the windows and takes your clicks was busy a third as much.

Fixed:

- A chat that did several things on the web at once was shown as done when the first one ended.

## 0.2.45

New:

- A list of your last notifications, up to 10, read or not. Click a notification's card in Shannon, or the new bell beside **Settings**. They're grouped by profile, then by project, each project in its own color, and what needs you comes first. Click one to go to its chat.
- **Sound on**, in that list, plays a soft sound when a chat is done. It's off until you turn it on.

Changed:

- A schedule that's done no longer sends a notification, bounces the Dock icon or adds to its number: some run every hour, or more often. Its circle turns blue under **Scheduled**, and that's all. A run that needs your answer still tells you, and so does one you've gone on with yourself.
- The card that tells you about a chat in another window names its project, in its color, and has an **Open chat** button.
- While Videos and Plugins load, you see Shannon's circle draw itself.

## 0.2.44

Changed:

- A schedule is now one session, however often it runs. Its chat shows the latest run, with the earlier ones above it: when each ran and how it ended, on one line. Click a line to read that run right there, or open it as a chat of its own to go on with it.
- Shannon no longer keeps an AI running for every run you haven't read. An hourly job left overnight has one, not one for each hour.
- A run stays a session of its own only while it works, needs you, is on your screen, or has a message you haven't sent.

## 0.2.43

Changed:

- A schedule is now one row under **Scheduled** in the sidebar, however often it ran. The row opens its latest run. When earlier runs are still there, it shows how many: click the number to see them, each with the time it ran.
- Reading a schedule's latest run marks its earlier ones as read too, so its circle goes grey at once. Its × closes them all.
- Each schedule keeps its place in the list when it runs again, and `⌘K` shows only its latest run.

Fixed:

- A new run of a schedule could close the earlier run you were reading. The one you're on now stays.

## 0.2.42

Fixed:

- Grok asks if you trust a folder the first time you use it there. A new Grok chat didn't show that question: it said "Starting Grok…", your first message was lost, and sending it answered yes for you. The question is now in the chat, with its two answers to click. A message you send first waits, and goes by itself once you've answered.
- Shannon no longer types a message into any Grok screen that isn't its message field.

## 0.2.41

Fixed:

- Chess, games and pings in a web tab could go silent for good once you had been away from the tab for a while, even after loading the page again. They now always have their sound when you come back. Pages like these also go on in the background, so a game can still call you.
- Netflix closes its player during a long pause. Pressing play then ran the film without any sound. Play now starts it again at the same place, with its sound, from the page, the toolbar or the play key.
- The play icon beside the address was green for a film that ran without sound. It's now green only for something you hear, and the list says **Playing without sound** when a site has turned its own sound off.
- A project's tile in the folded sidebar turned blue as soon as one of its chats was done, even with another still at work. It now stays orange while any of them works. Folded projects and **Scheduled** do the same.

## 0.2.40

New:

- **Videos**, a new page at the foot of the sidebar. It shows every video your chats made, with Claude, ChatGPT, Grok or Gemini, by project or by chat. Click one to play it right there, drag it into a page or a message, or go back to the chat that made it. `⌘K` finds them too.

## 0.2.39

Fixed:

- In the Chrome-like style, the + after your web tabs sat lower than the tabs once you had made them smaller with `⌘-`, and higher once bigger. It's now level with them at every size.
- With more web tabs than fit, making the tabs bigger or the window narrower could cut off the end of the one you're on.

## 0.2.38

Fixed:

- Dragging the line between the chat and the page in one browser profile's window moved it in every other profile's window too. Each profile now keeps its own split, and its own widths for the sidebar and the right panel. They start as you last left them.

## 0.2.37

Fixed:

- In a routine, the time you picked was cut off at the end ("7:00 AM" lost part of its M). It now shows whole, in every language, in a box like the ones beside it.
- In a routine, an hour typed as "1" was lost if you pressed Save right after it.

## 0.2.36

Better:

- ChatGPT, Grok and Gemini chats now work like Claude's in every case we could find. A message you send ChatGPT while it works shows in the turn it's part of. Work it starts by itself, for a goal or after an agent reports back, is a turn of its own. If it ends without an answer, the chat says why, such as being out of credits.

Fixed:

- In a ChatGPT chat, an answer could disappear when your next message had a picture: the message stayed gray, and its work covered the answer. Chats where that happened show it all again when you open them.
- Messages that start with a tag, such as "<div> is too wide", and messages sent from ChatGPT's code editor extension were missing from the chat.
- A Grok message with a picture could show as two.

## 0.2.35

Fixed:

- A ChatGPT chat could turn yellow and show a card with nothing to answer, only a "Latest" button, while it was still working. That was its terminal scrolled up. The chat now goes on showing that it works, also when text is selected or a step is open in the terminal, and takes your messages as usual.

## 0.2.34

Better:

- When an AI asks you something, you can type your own answer in the yellow card itself: it's the last row, "Something else". Questions over a web page and from the browser have it too. If the question goes away while you type, your words move to the message field.

Fixed:

- The first message in a new ChatGPT chat could say "Not sent" and need a second try from you. Shannon now keeps trying for half a minute by itself before it says so.
- Send did nothing while something else stood in the message field's place in the AI's terminal. Your message now waits and goes in after it.

## 0.2.33

Better:

- A window's name is now its profile, then the chat or the page in front of you there: "Work — Winter sale prices". You see it in the Dock when you point at a minimized window, in Mission Control and in the Window menu. Before, it was the folder, the command and the terminal's size.

Fixed:

- When Shannon opened again, chats that were only loading could turn yellow as Needs you for a few seconds, and some stayed blue afterwards. They now stay gray until they really ask you something.

## 0.2.32

Better:

- In the sidebar, an AI's logo has clear space around it inside the chat's circle, so the circle's color is easy to see: blue for done, yellow for needs you, orange for working.

## 0.2.31

Better:

- The message field over a web page is gone, and its setting "Chat on a page" with it. A page now has its whole space, and the chat is beside it when you want it: press ⌘J.
- In Web, an AI's question still shows over the page with its answers. Answer in chat, and Read answer when it's done, bring the chat up beside the page.
- Shannon no longer asks Claude to sum up an answer that comes in while you look at a page. It used a little of your plan each time.

## 0.2.30

Better:

- On Netflix, a click on the picture pauses and plays at once. Netflix itself waits a third of a second after every click, in case a second one makes it full screen. A double click still does, sooner too, and the film goes on as it was.

## 0.2.29

Fixed:

- Netflix pauses the moment you press Space or click. After the first pause of a film, every later one took about a second, and a click often did nothing the first time. Netflix also closed its player 30 minutes after that first pause, in the middle of the film.
- Sites now see which version of Safari your Mac really has, so the fixes they make for it work in Shannon too.

Better:

- When a site's own player doesn't answer Space or a click, Shannon steps in sooner.

## 0.2.28

Better:

- In the sidebar, the logo of ChatGPT, Grok or Gemini now sits inside the chat's circle, not beside it. All the names line up.

## 0.2.27

Fixed:

- Right-click a video, a picture or a link on a page, and Download Video, Download Image and Download Linked File now save it to your Downloads folder. They did nothing before.

## 0.2.26

Better:

- ChatGPT's questions are easy to answer. It can ask you something while it goes on working, and until now only its terminal showed that. The question now comes up in the chat, with its answers as buttons. You can also type your own answer, or skip it. The chat shows under Needs you, and your answers stay in the conversation.
- A question that has no answers to pick from shows as a card too, and you type your answer below it.

Fixed:

- Long answers from ChatGPT with an explanation beside them no longer get mixed up.
- When Shannon shows a screen from ChatGPT as it is, it leaves out the big empty space.

## 0.2.25

Fixed:

- ChatGPT at Ultra effort works in the chat again. Picking Ultra could show a yellow "ChatGPT shows this" box with ChatGPT's own empty screen in it, and the effort you picked next stayed unsent.

## 0.2.24

New:

- Chats in the cloud, for Claude and ChatGPT. In a new chat, pick Cloud in place of This Mac, and the AI works on its maker's own computers, on your project's copy on GitHub. A small cloud marks those chats. ChatGPT answers in the chat as usual. Claude answers on its page on claude.ai, which opens beside the chat, and "Continue on this Mac" brings the work back here. Grok and Gemini have no cloud Shannon can use yet.

Fixed:

- Closing a chat now ends its AI. The AI could stay at work unseen, taking memory, until you quit Shannon.

## 0.2.23

Better:

- The time until your limit starts over is easier to read: "resets in 3 days", then "resets in 5 hours", then "resets in 2h 10m" or "45m" once it's close.

Fixed:

- Pay by typing your card in one of your AI's tabs, and Shannon now offers to keep it, as it does in your own tabs. A card your AI typed isn't offered.

## 0.2.22

Better:

- The line under the message field says how much of your week is used and counts down to when it starts over: "12% used · resets in 3d 4h 12m". Another limit is named when it's the one that's close, such as the 5-hour one.

Fixed:

- With the sidebar folded, a click on a project didn't go back to the chat you were last on there once the project's list had opened under the pointer: the click only closed the list.

## 0.2.21

Fixed:

- A chat at work no longer shows the blue "done" circle. ChatGPT can ring the terminal's bell while it works, and Shannon took that for an answer.

## 0.2.20

Better:

- Stacked: the card underneath comes up once the pointer has rested on its edge for about a third of a second. Passing over it no longer switches. A click still switches at once.

## 0.2.19

Fixed:

- "Run in terminal" on a command that starts an AI: it becomes a chat of its own, next to this one, and the pane below closes. A second chat used to stay squeezed under the first.
- The buttons and words on a command name the AI of that chat: "Tell ChatGPT now", not always Claude.

## 0.2.18

New:

- The back and forward buttons on your mouse go back and forward on the page.
- Click the wheel on a web tab to close it, or on a link to open it in a tab behind this one.

## 0.2.17

Better:

- ChatGPT, Claude, Grok and Gemini show with their own icons instead of a letter in a box, everywhere in Shannon.
- In the sidebar the icon comes first, before the circle, and is the same size. Only chats with another AI than the one your new sessions start with have one, so a long list stays calm. Pick that AI in Settings › AI, "Start with".

## 0.2.16

New:

- Right-click a web tab for "Move Tab to Other Window", or a group's name for "Move Group to Other Window". With several windows of the same profile you pick which one.

Fixed:

- Dragging a tab in a window that wasn't in front did nothing but bring that window forward, so a window with one tab often couldn't be joined to another. The first drag now works, and a first click shows the tab.
- A window whose only tab is pinned can join a window that has no pinned tabs.

## 0.2.15

Fixed:

- Stop Claude before it answers, with Esc or the square button, and your message comes back to the message field with its images and files. It used to stay in Claude's own field, where it was mixed into your next message.
- A message you stopped and wrote again shows once in the chat, not twice.
- ChatGPT chats no longer say "Not sent" under a message ChatGPT did get.
- A few words under an image are no longer hidden behind "Show all".

## 0.2.14

Fixed:

- A ChatGPT, Grok or Gemini chat you hadn't written in yet comes back when Shannon opens again. It used to become a bare terminal.
- When an AI stops before you've said anything to it, a bar above the chat now has a button to start it again.

## 0.2.13

Fixed:

- New ChatGPT chats: the first message could get lost while ChatGPT was starting. Shannon now sends it again by itself, and says "Not sent" if that doesn't work either.
- A line of ChatGPT's own controls ("Local ⌃x b cycle") no longer shows up in the chat as something ChatGPT said.

## 0.2.12

New:

- Move a whole group of web tabs: drag its name along the row, out into a window of its own, or into another window of the same profile. "Move Group to New Window" is in its right-click menu too.

## 0.2.11

New:

- After your AIs have finished three jobs, a small card at the foot of the sidebar asks for a star on GitHub. One click adds it if you use GitHub's `gh`, or else opens the page. Say "Not now" and it asks once more, two weeks later at the earliest, then never again. It doesn't ask if `gh` says you've given one.

## 0.2.10

Better:

- The message field always shows the effort next to the model, also in a narrow chat. Its color gets warmer as the effort goes up: lavender, violet, pink, and all of them at Max. The dots you pick it with have the same colors.

Fixed:

- After switching to a model that has no effort, the last model's effort is no longer shown for it.

## 0.2.9

New:

- Ask in a chat to pause, change or delete a routine. Shannon asks you first.
- With the sidebar folded, Library, Design, Scheduled and Plugins are there as icons.

Better:

- A routine runs in the browser profile it was made in, and its sessions are listed in that profile's window only. You can pick another profile in its form.

Fixed:

- The pointer no longer flickers between an arrow, a hand and a text cursor over buttons and lists that lie on top of a chat, a terminal or a web page.

## 0.2.8

Better:

- Stacked is instant: the other card is there as soon as you point at its edge, without sliding open.

## 0.2.7

New:

- When an AI stops, for example because you were signed out, its chat keeps its name and shows a bar with Continue. It goes on with the same conversation, also after Shannon was restarted. "Not now" makes it a plain terminal.
- Search (⌘K) finds earlier sessions: conversations with Claude, ChatGPT, Grok and Gemini that aren't open any more. Pick one and it opens again. "Earlier Sessions…" in a project's menu lists that project's.
- What you wrote and didn't send is kept, also when you quit. Close its chat, and it's in Search under "Not sent yet".
- Deleted a message you were writing? "Undo delete" in the field, or ⌘Z, brings it back.

Better:

- The field over a web page and the one in the chat hold the same message.

Fixed:

- Shannon could close by itself, with all its chats and tabs, when an AI ended at the very moment it connected to the browser.

## 0.2.6

Fixed:

- A long message of yours, opened with "Show all", can be scrolled to its end. It stayed stuck to the top of the chat.

## 0.2.5

Better:

- When an AI needs you in the browser, its card stays with you. It follows you to the page it's about, side by side and stacked too, and it's the same in every window and profile. Before, on the page itself, only a small "Needs you" was left, without what to do.
- That card is easier to read: who asks, what it needs, then what to do, step by step. The next thing to click stands out: Show the page first, Done once you're there.
- Fold it to one line with the arrow in its corner. It stays folded everywhere until you open it.
- A long answer no longer carries you to its end while it's written. Chat stops where the answer starts, with your message above it, and you read down at your own pace. Scroll to the end, or click the round arrow, and it follows the end again.
- The list of accounts under a sign-in field always starts below the field, fits on the screen and scrolls. Each account is there once, and the one the page asks about is first.
- Suggestions in forms are one line each, without "From Chrome", and a word typed as Vichy, vichy and VICHY is one suggestion.
- With the sidebar folded, a click on a project goes straight back to the chat you were last on there. Rest the pointer on it for the list, as before.

Fixed:

- A message ChatGPT, Grok or Gemini didn't take was lost without a word. Shannon now checks that each one went through, and presses Return again if it's still in the terminal's field. If that doesn't help, the message stays in the chat, marked Not sent, with Send again and Edit, and you're told if you're elsewhere.
- After such a message, a "ChatGPT says" box repeated the answer before it.

## 0.2.4

New:

- When a new version is downloaded, Update ready shows at the bottom of the sidebar. Click it and Shannon restarts into it, with your chats and tabs open again. It asks first if an AI is working or a command is running. Before, the new version waited until you quit, which could take weeks.

Fixed:

- Saved passwords were offered on too many sites. Two people's pages at github.io, vercel.app and the like counted as one site, and so did some addresses on your network. Each now has its own, by the same rule that keeps their cookies apart. A site you said "Never here" to may ask once more.
- A few sites with a short name, like app.fly.io, didn't offer what you had saved on another part of the same site.
- A password only goes to the site you picked it on, also if the page goes elsewhere while your Mac checks it's you.

## 0.2.3

Faster:

- Many chats at once are light work. With 16 long chats open and 3 of them working, Shannon used 62% of a processor core and now uses 5%, and the window no longer stops for a second while they open, or once a minute after.
- Long chats are read about ten times faster, a page further up comes back three times faster, and a very long one takes 50 MB of memory to read instead of 750.
- A long ChatGPT, Grok or Gemini session opens without stopping the window, and takes a third of the memory.
- The Library is put together four to five times faster, and searching your history as you type is twelve times faster with a long one.
- The list that blocks ads is ready at once when Shannon opens; it was made again every time.

Fixed:

- Click a file an AI changed and, about one time in four with a chat working beside it, nothing opened. It always does.
- Click a file an AI names with a line, like `total.ts:40`, and now and then it opened at the top. It always goes to the line.
- Allowing speech recognition could close Shannon.
- Closing the first half of a split lost what was kept for the other: a message waiting its turn, the model you had just picked, whether you looked at the chat or the terminal.
- Removing a profile also forgets the tabs you had closed in it, and the sites it never offers to keep passwords for.

## 0.2.2

New:

- The right panel has a third list, Pull requests: the ones waiting for a look, and the ones merged lately. It's always there, also with nothing changed. For a project that isn't on GitHub it says so, and your AI can put it there.
- A new start, the first time Shannon opens: 5 steps on one card. Pick your AI (Claude, ChatGPT, Grok or Gemini) and get it installed and signed in right there, Chat or the terminal, your old browser brought over, how it looks, and how you know it needs you. Then your first chat starts, 4 small cards point at the places to know, and a short list in the sidebar says what's left to try. Seen it before? Help › The First Steps and Help › Show Me Around.
- The card that asks you to sign in to your AI can be put away: Not now.
- Bringing Chrome over is many times faster: a profile with 1,400 sites takes about 7 seconds instead of a minute and a half. And you don't have to wait for it: close its window and it carries on while you use Shannon.

Fixed:

- ChatGPT and Gemini, when Shannon installed them for you, didn't start: a new chat only said the command wasn't found.
- Claude with an API key, and no plan, started without its key.
- On a Mac where Claude had just been installed, a new chat couldn't find it until you had set up your terminal yourself.
- If you only use ChatGPT, Shannon asked you to sign in to Claude for good, and what you asked from a page or a new tab went to Claude. It goes to the AI you use.
- The right panel showed the folder a chat started in, so a chat whose AI works in a copy of the project (a git worktree) had no changes and no pull request to show. It follows the AI to its copy.
- Netflix could go silent in the middle of a film, with a play button over it and the picture still going. It thought it had been paused for half an hour, because the browser had started the video again without its player knowing. The browser now asks Netflix's own player to play and pause, tells it when the video was started from elsewhere, and starts the film again where it was should it still close. Does it still happen to you? Tell us.
- The list you pick in the right panel is remembered per project. Picking All files in one hid the changes and the pull request in the others.
- The window could stop answering for seconds while a Chrome with many sites was brought over.
- Some sites showed a letter instead of their icon in tabs, for good: the ones with no icon at the usual address, like pages on GitHub Pages. And a site that got a new icon kept its old one. The icon a page names now always wins.

## 0.2.1

New:

- A chat in another profile that's done or needs you tells you in the window you're in: a small card opens from that profile's picture at the foot of the sidebar, with the chat's name and what it asks. After a few seconds it folds back into the picture, which pulses until you rest the pointer on it or click. Resting the pointer opens the card again; a click goes to the chat. When you're in another app, macOS's own notification tells you, as before.
- Pay with a card on a site and Shannon offers to keep it, as it does for passwords, or to update the date of one you have. It works when the page keeps the card's fields in boxes of the payment company. The card goes in your Mac's keychain, in the profile you're in; the code on the back is never kept.

Fixed:

- Chat is quieter. When Claude sums up a long conversation to make room, by itself, nothing shows anymore, and work it did across it is one answer with one list of changed files. Commands and agents that end are one short line in plain words ("3 agents finished", "2 commands ended, 1 failed"), with the names under the pointer. A lost connection that Claude got past goes away.
- With the sessions in a row at the top, news from another profile didn't show at all. It's beside Settings.
- Chats you hadn't read were gray again after you quit and reopened Shannon. They stay blue until you look at them, and so do the ones in a window you closed and open again.
- An answer to something you asked in the first half minute after Shannon opened wasn't told: no blue circle, no notification.

## 0.2.0

New:

- A new interface, in black and white, light or dark as your Mac is. Color is kept for what a chat is doing: orange works, yellow needs you, blue is done, green runs beside the chat. The same in all three browser styles, down to a small window.
- Every button sits with what it belongs to: your chats on the left, a chat's buttons in its header, the page's by the address, and the right panel is the project only. Library, Design, Scheduled and Plugins are at the foot of the sidebar; your commands and what you copied are behind the + in the message field.
- Side by side, a link between the chat and the page keeps the two together: open one, the other comes too, and the page reloads when Claude finishes.
- What's playing, beside the address: pause it, mute it or go to its tab, from any tab.
- When Claude works in several tabs, they share one button at the right of your own tabs; it opens all of them as small live pictures.
- Agents and commands Claude started are listed in the chat, each with what it's doing and how long it has been at it.
- A new app icon, and a shorter welcome.
- Quitting takes holding ⌘Q, or pressing it twice, as in Chrome: pressing it once by mistake only says so. Shannon › Warn Before Quitting (⌘Q) turns that off.
- See how much of your plan you've used, under the message field: the weekly or 5-hour limit, when it resets, whether you'll run out before then at this pace, and whether you're now paying for extra use. Click it for every limit. For Claude and ChatGPT plans; Settings › Chat turns it off.
- From your changes to a pull request in the right panel (⌃⌘S), without a terminal: name it, describe it (or let Claude write both), tick what goes in, and one button makes the branch, commits, pushes and opens it. Later changes go to the same pull request. Rename it, mark it ready, merge it and go back to the main branch from there too. Files that usually hold passwords or keys are left out unless you tick them, and nothing is ever force-pushed.
- See what changed, line by line, beside the chat: click a file in the right panel for its changes, or the whole file with its changes marked. Browse and search all of the project's files the same way, and open someone else's pull request to read what it changes. ⌘F finds, Esc closes.
- The right panel is kept per profile, as the left sidebar is: closing it in one profile leaves the others as they were.
- The Mac stays awake while an AI works, so a long task goes on through the night, on battery too. The screen still turns off, and the Mac sleeps as usual once the work is done. Settings › General can keep it awake all the time Shannon is open, for scheduled tasks, or never. Closing the lid still puts it to sleep.

Fixed:

- A site's video player can stop answering (seen on Netflix): the space bar, the play button and the Mac's play key do nothing until the page is reloaded. When that happens, the browser now plays or pauses the video itself. Still stuck on a site? Tell us which one.
- A video could jump back to where you once were in it, on sites that remember the place themselves.
- A file a site sends to keep (a CSV, a text file) opened as a page. It's downloaded.
- Shannon could stop for up to a minute when a terminal opened, on a network that was slow to say the Mac's name.
- The window laid itself out again several times a second while the chat you're in worked. It rests now, and uses less of your Mac.
- "Claude shows this" covered the page in a tall window.
- A file moved to another folder showed as one deleted and one new. It's one line, moved, and the pull request has it as a move.
- Settings, Search and the dialogs were cut off in a small window.
- A command or a file Claude asks about always shows where you say yes, over a page too, with what it's for.
- The numbered steps of a plan could be taken for the answers to pick from.
- Changing your saved cards while the keychain couldn't be read could lose the others. It says so instead.
- ⌘G and ⇧⌘G go to the next and the previous match while you type in the page's find field too.
- Chat shows everything the terminal does. Whatever stands where an AI's message field should be is in Chat too: ChatGPT's "Update available", a folder to trust, a sign-in, a command to allow, or a screen Shannon doesn't know, with its answers and keys as buttons, and the session's circle turns yellow. What an AI's app says beside its answers (a usage limit reached, a lost connection, a command's result) shows in the conversation, and if one answers only in its terminal, Chat shows that.
- A ChatGPT chat begun more than a day ago came back empty in Chat until its next answer. It opens with its messages, also one ChatGPT packed away after a week, and a chat with none to show says why.
- A message written while ChatGPT, Grok or Gemini asks something waits until you've answered. It used to be typed into the question, where it could pick an answer.
- ChatGPT starts again by itself, in the same conversation, once it has updated, and says why if it couldn't.
- Your first message in a new chat shows as soon as you send it, and a message waiting for its turn stays in sight however long the AI works.
- The button back to the latest message could show while you were already there.
- Web addresses in Chat open in a tab however they're written: as code, in a sentence, a table or a code block, in your own messages and what commands print, with or without https:// (`localhost:3000`, claude.ai/settings).
- What Claude's agents report back to it no longer fills the chat as if you had written it. An agent that ends is one line at most, and only when it's what set Claude to work again; what Claude writes along the way stays among its steps (Show steps), so the chat holds your message and its answer.
- An answer could disappear from the chat when an agent reported back after it.
- "Ask Claude" starts Claude, also in a project that starts its chats with another AI. New Session follows the project's own AI, not only the one in Settings › AI.
- The short summary over a page sent ChatGPT's, Grok's and Gemini's answers to Claude. Only Claude's own answers are summed up now; the others say they're done.
- In a private tab, clicking the shield let the ads through everywhere but there, and wrote the site down. It works on the private page, and is forgotten with it.
- With the ad blocker off, its list isn't fetched any more.
- Bringing a Chrome profile over again replaced your bookmarks and cards with Chrome's. It adds what's new and leaves yours, and a password you changed here isn't put back to the old one.
- ⌘, opens Settings, which its button promised, and Shannon › Settings… does too.
- ⌃⌘4 shows the page alone from inside a page that uses the same keys.
- Closing or quitting while an AI works says which one, not always Claude.
- "Show the page" is no longer cut short in a narrow chat.

## 0.1.1

New:

- Web tabs drag as in Chrome. Pull one out of its row and it gets a window of its own; drop it on another window of the same profile and it joins that one. Esc puts it back. Each window now has web tabs of its own, they all come back when Shannon reopens, and ⇧⌘T reopens a closed window with its tabs.
- A fourth view, Stacked (⌃⌘3; Web moves to ⌃⌘4): the chat and the page as two cards, the one you're using nearly full width. Rest the pointer on the edge of the other and it comes up. Drag the edge of the top card to resize it.
- Private browsing (⌥⌘N): no history, no saved tabs or passwords, and its cookies and sign-ins are gone when its last tab closes.
- The Web Inspector: ⌥⌘I shows it beside the page, ⇧⌘C picks an element, ⌥⌘J opens the console.
- Pull requests in the right panel (⌃⌘S): your branch's pull request with its checks and reviews, and the repository's open ones. When a check fails or a review asks for changes, one button asks the chat's AI to fix it. It uses GitHub's own tool, gh, signed in as you.
- A green circle for a chat that's free while agents, shells or a workflow it started still run.
- The model list has every version Claude Code offers, and the chat names the one it uses.
- The opening screen: the circle draws itself, settles, and keeps moving while your chats and pages come back.

Fixed:

- Switching to Shannon took a second or more on a Mac with Accessibility › Zoom on.
- Facebook's Ads Manager stuck on "Loading your ad account".
- A page that fails because the network blinked now tries again by itself before it says it couldn't open.
- The effort slider went back to where it was after you let go.
- A sign-in page a program opens from a chat goes to that chat, in its profile, and says who opened it, even with several chats at work.
- A Claude that asks something before its chat starts (resume from a summary, trust a folder) shows as Needs you.
- ⌘+ and ⌘− size the sidebar and the web tabs separately: the one under the pointer.
- The web tab you're on always shows its close button, and the Chrome style's New Tab button stays in sight when the row is full.
- The toolbar was cut off in windows about 1,000 to 1,150 points wide with the sidebar open.
- An answer about the camera, microphone or location holds for the profile, whichever window you're in.

## 0.1.0

The first version of Shannon.

- Shannon updates itself: a downloaded copy checks for a new version once a day, fetches it in the background and installs it the next time you quit (Shannon › Check for Updates… to do it now). Each update is signed, and Shannon refuses one that isn't. A copy built from source never replaces itself.
- The dot in front of each session is now the O from the new branding: three thin lines on one circle. Working, they keep changing shape and run clockwise; Needs you, the O turns yellow and swells slowly every 3 seconds with a ring rippling out; Done, it turns blue and holds still; nothing new, a grey circle. Opening Shannon, three wavy lines draw themselves above the name and settle into one full circle. All of it plays in the window server, as the old dots did: a working session still costs about 3% of a CPU. With Reduce Motion on, the opening O holds still; the small ones keep moving, as the system's spinners do.
- Chat no longer scrolls up and down by itself in a long session. A ChatGPT turn of hundreds of steps (persistent mode) was over Chat's limit on its own: scrolled to its top, Chat read the earlier messages, let the long turn go, read it back, let the earlier ones go, about once a second. Chat now never lets go of what's on screen or near it, and earlier messages can always be scrolled to. A model of every way of paging and scrolling (specs/ChatPaging.tla) checks that Chat settles and keeps what you read; it reproduces the old loop.
- Long AI sessions are much lighter: a working session costs about 2% of a CPU instead of a third. Working dots and spinners run in the window server instead of redrawing the window 8 to 20 times a second; a turn shows its last 100 steps (more with "Show earlier steps") instead of redrawing hundreds with each new one; and a tab reads a long session file in the background, where it froze the app for 2 seconds at each launch. scripts/perf/run.sh measures it.
- ⌘+ and ⌘− with the pointer over the sidebar or the web tabs make them bigger or smaller (80% to 160%; ⌘0 back), text, icons and rows together, as they zoom a page or Chat with the pointer over those. The size is kept. Chrome-style tabs grow only a little: their band holds the window's buttons.
- The O is everywhere a chat says what it's doing, not only beside its name: Chat's working line, the step under way and each agent at work move as the O does, a finished turn ends on the settled blue O, and the stop button in the message box is a square drawn the same way, its three lines moving while Claude works.
- The folded sidebar shows each project's O in the top-left corner of its tile, as its sessions' rows do (working, Needs you, done), in place of the plain dot; so does the picture of another window with news.
- Shannon no longer quits at launch when its browser folder sits in a very deep folder: its connector for Claude apps stays off there instead.
- The sidebar no longer writes "Working" or "Done" beside a chat; the O already says so. Only "Needs you" is spelled out.
- Opening Shannon leaves every conversation gray. A conversation reopened at launch turns blue only for an answer to something asked since: its loading, or a turn its transcript left open, no longer reads as new.
- The sidebar shows what belongs where: a project's sessions are set in under its name, Scheduled runs sit in a box of their own as a group's sessions do, and sessions in no project are listed under "Other sessions" instead of under the last project.
- A message sent to ChatGPT, Grok or Gemini while it works is no longer lost. ChatGPT dropped one typed mid-turn without ever running it; Shannon now keeps it, shown as queued, and hands it over once the answer before it is done, in the order you sent them.
- Quitting no longer asks to stop "2.1.353": that's Claude, whose own install names its program by its version. It's called by the name it was started with (claude), so an idle Claude doesn't hold up quitting (its session comes back when Shannon opens), and a tab's title no longer says "· 2.1.353".
- A page served from your Mac (localhost, 127.0.0.1: an app you're building) asks for the microphone or camera once, not again at each start: apps pick a new port each time, and each port counted as a new site.
- A site that asks for a passkey (Shopify's "Verify your account", a "Use passkey" button) now says that passkeys don't work in Shannon yet and offers another way or Safari, instead of doing nothing. Shannon's refusal never actually reached the pages, and a site checking for passkeys in a frame of its own found none and gave up without a word.
- Coming back to a chat (clicking its session, or a tab linked to it) shows it where you left it, still. It used to appear at its end and slide to your place, and the message box grew a row of buttons as it appeared, with an animation that moved the whole conversation up; an empty box now stays one line.
- Claude sessions get the same: Chat and the terminal on a long Claude session cost what ChatGPT's do (2% of a CPU working, 7% with lines arriving, measured on a 190 MB transcript). Opening a Claude tab no longer reads its transcript on the app's thread: where its title was far back, that took up to 26 seconds of frozen app; titles are now found in the raw file without reading every line. Grok and Gemini share ChatGPT's reading and Chat, so they get all of the above; an older Gemini's session file, rewritten whole on each change, is read in the background too.
- Claude's tabs in the browser rest once its chat is idle (2 minutes after its turn ends; 10 for a Claude outside Shannon), as your own tabs do out of sight, and run as if on screen again the moment Claude uses the browser. Awake, a page Claude was done with kept drawing 60 frames a second for nothing.
- The browser does less in the background: a playing video's place is saved once a minute instead of every 5 seconds (and at a pause, a jump or quitting); a tab whose title ticks ("(3) Inbox") no longer makes the address bar and start page recount your history; a page's color is read only for the page you see; the form-filling script looks at each field once instead of the whole page at every change; closing tabs that never loaded no longer starts a web process for each; the ad-blocking list compiled at each launch is reused when it hasn't changed.
- Links to files open them, in Chat and in the terminal: a web page in the browser, an app started, a folder in Finder, a download (.zip, .dmg…) saved to your Downloads and shown in Finder, a document in its app, text and code below to edit. "✎ edit" next to a web page's link opens it to edit, and right-click any file link for Edit in Shannon, Show in Finder, Save a Copy to Downloads and Copy Path. In the terminal, a link ChatGPT shows opens in Shannon instead of ChatGPT's own viewer, which showed a page as code and an app as "not a file". ChatGPT's file citations show as links in Chat instead of raw text.
- A routine's runs no longer pile up with your sessions: they're under Scheduled in their project, one line folded, with a dot when one is done to look at, and a run you've seen gives way to the next. A routine that's a job for something else can leave the sidebar entirely (List its runs in the sidebar, in the routine); you hear from it only if it needs you.
- Space pauses a video again after it leaves full screen, instead of a beep. WebKit put the page back in the window but not always the keyboard, so keys went nowhere; the page now takes the keyboard back, and a key that reaches a window where nothing has the keyboard goes to the page you were using.
- What you type in a form (a customer ID, an order number, a name) is kept with the site and the field, and offered under that field next time, this site's first, as Chrome does. Chrome's own entries come over when you import, and once for profiles brought over before. Passwords, card numbers and one-time codes are never kept, nor anything typed in Claude's tabs. See and forget them in Settings › Form Entries, or with the × in the menu.
- ⌘1…⌘9 and ⇧⌘[ ] go down the sidebar as you see it, projects and pinned sessions in the order you put them. They followed the order sessions were opened in, so ⌘1 often went somewhere else.
- A ChatGPT session reopened in a folder no longer takes over a new session started next to it. The new one's chat stayed empty, with its effort stuck on what you'd picked, and the reopened one showed the new conversation in place of its own and saved it as its own, so quitting would have reopened it there and lost track of the old one. A reopened session now keeps to its own conversation by its id, a new one to the conversation begun after it started, and a tab never saves another tab's conversation as its own. Which file is whose now comes from the file each ChatGPT app has open, and a model of every order of these steps (specs/AISessions.tla) checks that a tab never shows or saves another's conversation; it caught a second way it could happen, now closed.
- Permissions (in the welcome and Settings › Permissions) now also cover speech recognition, for websites that listen, and location, for maps and store finders, which each site still asks for with its own card. Shannon tells macOS what it uses location and the local network for, so pages on your network and a site's location request work instead of failing quietly.
- A page that asks for your microphone or camera (a call, a voice note, dictation in the page) gets a card asking you, as Chrome's bubble does. Allow is kept for the site in its profile; Don't Allow until Shannon quits. Pages on your Mac and dictation in a page were turned down without asking before, and Shannon now tells macOS what it uses speech recognition for, which pages' dictation needs.
- A project's start buttons pick their AI from a menu (Claude, ChatGPT, Grok, Gemini, or no AI), with commands to run first if you like (`nvm use 20`); no more typing `claude`. A button with no AI runs its command, as before. Buttons saved as `claude` or `npm install && codex` become that AI, with what came before it run first.
- A second ChatGPT, Grok or Gemini session in the same folder no longer shows the first one's conversation: it took the other session's file until it had written its own. Each session now keeps to its own file.
- When ChatGPT, Grok or Gemini stops to ask you something in its terminal, Shannon knows: the chat shows the question, its project gets the Needs-you dot and you get a notification, named for that AI. It used to know only a few questions by heart, and missed Codex asking to let a tool of Shannon's browser run, so a session sat there for an hour as "Working".
- The address bar shows where a page on your Mac is (`~/Documents/…/page.html`) when you're not typing in it, and a local server with its port (`localhost:5173/app`). Both used to leave the bar empty.
- Each browser profile keeps its own sidebar: folding it in one profile's window leaves the others open, and a window that switches profile shows that profile's sidebar.
- A window whose chats you've all closed comes back when Shannon reopens, in its profile with its pages. It used to be left out, so you had to open the profile again.
- Videos pick up where you were when Shannon reopens: YouTube through its own `t=`, other sites by moving their video there once it loads. Short clips, and videos nearly at their end, start over.
- Setting up another AI happens in Settings › AI, with no terminal: Install shows its progress (a bar while it downloads), then Sign In opens the maker's page and the row says to finish there, then shows it's signed in. Codex comes as OpenAI's own program for Macs, and Gemini brings Node along when the Mac has none, both into Shannon's folder, so nothing asks for your password. A failure says what went wrong, with Try Again and Copy Details.
- Model and effort look like ChatGPT's app, for every AI: the effort in large type, the model under it (click for the list), and a slider for the effort. Another AI's session shows its own models and can be changed before its first answer; it used to show Claude selected and not let you pick.
- A site that asks for a passkey (Facebook's "Use passkey") no longer just does nothing: a card on the page says passkeys don't work in Shannon yet, to pick another way (password, code), or finish that step in Safari with one click.
- A page stuck loading comes back on a second reload: reloading the same page again within a minute starts it from scratch, without the service worker and cache the site kept (an old one left Facebook Ads Manager on "Loading your ad account" for good).
- A code or sign-in Claude asks you for in the browser answers itself: once you've entered it in the page and the page moves on, Claude carries on without you clicking "I entered it". A code question gets a Code field where macOS offers the code Messages just received; picking it sends it at once.
- Typing in the chat while Claude works in a page beside it: the keyboard stays in the chat when Claude moves between its tabs or brings a page up.
- Pages on this Mac (localhost, 127.0.0.1) each show their own icon, by port, instead of another local site's.
- A chat kept with a page brings that page back when you return to it: clicking back into the chat after looking at another tab, or going from Chat to Side by side. Pages that are files on your Mac (a design Claude made) now link too.
- Reopening Shannon puts its windows back in the order you left them: the one you were in comes back in front, with the keyboard (it used to be whichever window was made last).
- Dragging a web tab in the top row (Chrome's way) moves the tab, not the window. The Mac moves a window by its title bar before the app hears of the press, so the window now holds still as soon as the pointer is over the tabs, before any press: a tab drags along the row, out into a window of its own, or into another window. The empty part of the row still moves the window.
- In the folded sidebar, projects can be dragged up and down to reorder them, as in the open sidebar. A project's tile was a button, which kept the mouse to itself, so it never started a drag.
- Permissions for every AI, picked in the chat's details next to the model and effort, with each app's own choices: Claude and Gemini (Ask first, Accept edits, Plan first, Auto, Never ask), ChatGPT (Read only, Ask first, Approve for me, Full access), Grok (Ask first, Auto-review, Always approve). Shannon changes them the way each app takes it, mid-answer where the app allows, otherwise as soon as it's done; a mode that never asks shows in red.
- Changing the model or effort while the AI is answering no longer snaps back: your pick shows at once and is sent the moment it's done (it used to be ignored mid-answer). GPT's effort now shows what Codex actually uses, instead of your Codex settings' default.
- One "Chat" on screen: a session's header has a terminal button (lit while Claude Code's terminal shows) in place of its own Chat · Terminal switch, and its split button splits down.
- ⇧⌘T reopens the web tab you closed last, as in Chrome (again for the one before; tabs closed together come back together). New Session moves to ⇧⌘N.
- ChatGPT's models and effort are always picked in Shannon, never in Codex's terminal: the list comes straight from Codex, starting from the model and effort your Codex settings use. Checking Codex no longer stalls when a helper it starts keeps running.
- Each project picks the AI its + starts (project settings › New sessions), or follows Settings › AI. New projects no longer get a "claude" start button.
- Back on a tab you were typing in, the keyboard is back in the field you left, as in Chrome and Safari: copy a code in Gmail, go back, paste. The address bar keeps the keyboard when it has it.
- Apps Shannon opens (Passwords from a password field, Safari and Passwords for importing, System Settings for permissions, files in their apps) come forward ready for clicks. Since macOS 14 an app comes forward only when the app in front hands over; Passwords used to open over Shannon but take no clicks until you went to another app and back.
- Dictation's microphone and language menu at the cursor in Chat: the message field was laid out half a point taller than the box around it, so it sat scrolled by that sliver, and macOS hides its cursor accessories (dictation's languages among them) when it takes the cursor for scrolled out of view. The field now matches its box exactly.
- A chat with more than four tabs shows them as one: their icons stacked, with how many. Pointing at it lists them all by title and site; click one to watch it, or close it from there.
- Permissions in one place: the welcome has a step (and Settings › Permissions) listing what Shannon uses from macOS: notifications, files and folders, microphone, camera, screen recording and controlling other apps, each with why. Allow asks macOS; the ones only System Settings can turn on open the right page there with a small guide under its window: Shannon to drag into the list, or the switch to turn on. Shannon watches, and the moment it's on the guide goes and Shannon comes back with a check. Allow All goes through them one after another. If macOS has Shannon quit and reopen, the welcome comes back where it was.
- Chat for every AI: ChatGPT's Codex, Grok and Gemini sessions show in Chat like Claude's (your messages, what it did, its answer, working and done, the usage meter), read from each app's own session file. Whether you're signed in is asked of each app itself (`grok models`, `codex login status`), and the models offered are the ones its app lists for your account, never guessed.
- Other AIs beside Claude: ChatGPT (Codex), Grok and Gemini, each through its maker's own app, signed in with your subscription or an API key (Settings › AI: install, sign in, API key, sign out, remove). The model name in the message field picks the AI; another one starts a new session beside the chat. New sessions can start with any AI (Settings › AI), the project + menu offers each, sessions show their AI in the sidebar, routines can run with any AI, and Design, Plugins and the Library say they're Claude's.
- Ads and trackers blocked by default (Settings › Browser): calls to known ad servers from other sites never leave the Mac. Measured on 48 major sites: none broke and none asked to turn a blocker off; HuffPost 8.0 → 1.2 s, weather.com 7.5 → 1.2 s, Yahoo 6.5 → 1.7 s. Google, Shopify, QuickBooks, PayPal, Stripe, Claude and other work sites are never touched; the shield in the address bar lets a site show its ads.
- Loading ahead (Settings › Browser): as the address bar completes to a site you've been to, it loads out of sight, and Return shows it already loaded (Wikipedia 460 → 32 ms in a new tab). Pointing at a link to another site opens its connection.
- "Show the page" goes to the page the question is about: the tab Claude names, else the site the question names ("sign in at dash.reviews.io"), not whatever tab Claude touched last. A question about several pages has a button for each; Claude is asked to keep one task per question.
- Faster opening: the tab you see loads alone first, then the six tabs nearest it, two at a time; the rest load when you go to them. Before, every tab started at once and the one on screen waited its turn.
- Model and effort in Chat: the message field says both ("Opus 5.5 · High"); click it to pick another model or effort in one click, sent to Claude as /model and /effort.
- A chat that's done or needs you in another window (another profile's) shows as one quiet line at the foot of the sidebar, with that profile's picture; a click goes there and opens it. Folded, the sidebar shows the picture with its dot.
- Dictation in Chat: what you say no longer shows under the placeholder, isn't wiped while you speak, and the field keeps the Mac's own cursor, which carries dictation's language menu.
- The folded sidebar's lists follow the pointer from project to project at once, and go as soon as it leaves.
- Sound in tabs, as in Chrome: a speaker in a tab while it plays (click it to mute the tab), a player in the toolbar to pause, play or mute whatever plays in any tab and go to it, and a video in a tab you've left still answers the play/pause key.
- Chrome-like tabs drag instead of moving the window, and the tab you're on stays in sight when there are more than fit.
- Claude Code sessions in projects, with groups, split panes, and each session's chat.
- A browser inside the window: tabs, groups, profiles, passwords, bookmarks and devices.
- Three views: Chat, Side by side, and Web, where the chat floats on the page or sits below it.
- One line above the message field for what Claude asks, does and has done, in every view.
- Claude drives the browser in tabs of its own: a group per session, in its project's profile.
- Pages a session opens for you say which session asked, and take you back.
- claude.ai designs scroll when shown full screen, as they do in Chrome.
- Opening: the chats and page you see come back first, the others resume behind, and the wordmark is written more slowly.
- The app icon is the SA monogram.
- Chrome-like style: tabs drag along the row, out into a window of their own, and back into another window's row.
- Web addresses in Chat open in Shannon when written out plainly or as code, not only as links.
- Saved passwords in Claude's tabs while Claude waits for you to sign in; a password left in a field is emptied when Claude goes on.
- A page a chat opens while you're elsewhere (a sign-in a tool asks for) waits in that chat's profile and comes up when you go to the chat or pick "Show the page", which goes to that page.
- Search everything with ⌘K, and go through your windows with ⌘`.
- Three browser styles: Cards, Safari-like, and Chrome-like.
- Library, Design, Scheduled and Plugins in the sidebar: what Claude made in your chats, a place to ask for a
  design, routines that run on this Mac on a schedule (Claude can make them too), and Claude Code's plugins.
- A welcome the first time Shannon opens: how it looks, bringing Chrome or Safari over, and four things
  worth knowing. Safari's bookmarks, history and passwords come from the file Safari exports.
- Settings by what you came to change: General, Appearance, Chat, Commands, Claude, then Passwords, Cards
  and Privacy. Web links always open in Shannon.
- The opening wordmark keeps writing while windows, chats and pages come back, and says what's still loading.

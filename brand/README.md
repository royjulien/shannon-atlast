# Shannon Atlast brand

The logo is a circle made of three thin lines that never stop crossing each other: several AIs and a browser, in one ring. It's
always on black. Keep a sixth of its width clear on every side.

Send these files to anyone who asks for the logo:

| File | Use |
| --- | --- |
| `app-icon-1024.png`, `app-icon.svg` | The app's icon, full bleed: macOS and most sites round the corners. |
| `icon-512.png` | The same, smaller. |
| `mark-on-black.svg` | The circle alone, with no background. |
| `mark-black.svg`, `mark-white.svg` | The circle in one color, for printing. |
| `wordmark-on-*.svg` | The name alone. |
| `favicon.svg`, `favicon.ico`, `favicon-16/32/48.png`, `apple-touch-icon.png` | Websites. Small sizes have thicker lines, so they stay sharp. |
| `social-card.png` | 1280 × 640, for GitHub and link previews. |
| `app-icon-black*`, `favicon-black.svg` | Copies kept because other sites link to them. |
| `ideas/` | Old logos. Don't use them. `ideas/one-and-zero/` is the bar and ring the app had until December 23, 2026. |

`scripts/app-icon.swift` draws the icon in `Resources/`. Copy `Resources/AppIcon.png` here when it changes.

## In the app

The circle is the app's icon, the opening, and the small circle in front of every chat, whose color says what that chat is
doing. `Sources/AtlastKit/VoiceRing.swift` draws it.

| Color | On black | On white | The one thing it means |
| --- | --- | --- | --- |
| Orange | `#F08A5D` | `#B5502E` | Claude is working |
| Yellow | `#F2C14E` | `#8A5A00` | Claude needs you |
| Blue | `#5B9FE6` | `#0A5FC0` | Done, and you haven't read it |
| Green | `#4FD1A5` | `#0F7D62` | Something still runs beside the chat |
| Red | `#FF8F86` | `#B3261E` | It failed, or it deletes something |

Everything else is black, white and gray.

## The logo and the name

The name is set in Cormorant Bold after the title of the film *Cloud Atlas*. It's used only for the name.

| Color | Hex | Use |
| --- | --- | --- |
| Orange | `#F08A5D` | The circle's first line |
| Dark orange | `#D1684E` | Its second line |
| Rose | `#E0475B` | Its third line |
| Black | `#000000` | The ground, everywhere |
| Bone | `#F3F1EF` | Letters on black |

Type: Jost for everything but the name (Bold and tight for headings, Regular for text), SF Mono for commands. Jost and
Cormorant are under the SIL Open Font License.

```html
<link rel="icon" href="/favicon.ico" sizes="32x32">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
```

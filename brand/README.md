# Shannon Atlast brand

The logo is a one and a zero: one bit, the smallest piece of information, and the word Claude Shannon's 1948 paper was the
first to print. The one is also a text cursor (Shannon, the chat). The zero is also a globe (Atlast, the browser).

It's drawn on squares: the bar is 3 wide and 12 tall, the gap is 1, the ring is 12 across and 3 thick. Keep 3 squares clear
on every side.

| File | Use |
| --- | --- |
| `lockup-on-*.svg` | The logo beside the name, with the film's hairlines. 300 px wide or more. |
| `lockup-small-on-*.svg` | The same without the hairlines, for headers and anything under 300 px. |
| `stacked-on-*.svg` | The logo above the name, for covers and posters. |
| `mark-on-*.svg`, `mark-black.svg`, `mark-white.svg` | The logo alone. The last two are for one-color printing. |
| `wordmark-on-*.svg` | The name alone. |
| `favicon.svg`, `favicon.ico`, `favicon-16/32/48.png`, `apple-touch-icon.png`, `icon-512.png` | Websites. Small sizes have a wider bar and ring, so they stay sharp. |
| `app-icon.svg`, `app-icon-1024.png` | App icon artwork, full bleed: macOS rounds the corners. |
| `app-icon-black.svg`, `app-icon-black-1024.png` | The same in black, for test builds. |
| `pattern-on-*.svg` | ATLAST in ones and zeros. |
| `social-card.png` | 1280 × 640, for GitHub and link previews. |
| `ideas/` | The ten logos this one was picked from. `ideas/earlier/` has the SA letters and the overlapping shapes. |

## In the app

The app itself uses the circle: three lines that never stop moving, on black. It's the app's icon (`Resources/AppIcon.*`, drawn
by `scripts/app-icon.swift`), the opening, and the small circle in front of every chat, whose color says what that chat is doing.
`Sources/AtlastKit/VoiceRing.swift` draws it.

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
| Orange | `#D97757` | Claude's orange, the main color. Text on it is black, never white. |
| Black | `#0B0A09` | Letters, buttons, and the ground wherever the app is shown |
| Cream | `#FAF6EE` | The page |
| Bone | `#F3F1EF` | The bar on orange, letters on black |
| Stone | `#5F5952` | Small text on cream |

On orange the bar is bone and the ring black. On black the bar is orange and the ring bone. On cream the bar is orange and the
ring black.

Type: Jost for everything but the name (Bold and tight for headings, Regular for text), SF Mono for commands. Jost and
Cormorant are under the SIL Open Font License.

Buttons follow the logo: the main one is a solid bar with 4 px corners, the second one an outlined pill.

```html
<link rel="icon" href="/favicon.ico" sizes="32x32">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
```

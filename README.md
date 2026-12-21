<div align="center">

# O

### clippo · doto · pomo · noto · writo in one native menu bar app

[![Download DMG](https://img.shields.io/badge/Download-o.dmg-black?style=for-the-badge&logo=apple)](https://github.com/lowgame/o/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-black?style=flat-square&logo=apple)](https://github.com/lowgame/o)
[![License: MIT](https://img.shields.io/badge/License-MIT-lightgrey?style=flat-square)](LICENSE)
[![X (Twitter)](https://img.shields.io/badge/X-@hiimthelowgame-black?style=flat-square&logo=x)](https://x.com/hiimthelowgame)

<br/><br/>

<img src="Resources/AppIcon.png" width="128" alt="O Hub Icon" />

<br/><br/>

*Strictly 3 colors. Zero friction. Unified menu bar orchestration.*

</div>

---

## What is `o`?

**`o`** is the whole **Family O** suite in **one native app**: [**clippo**](https://github.com/lowgame/clippo), [**doto**](https://github.com/lowgame/doto), [**pomo**](https://github.com/lowgame/pomo), **noto** and [**writo**](https://github.com/lowgame/writo) live inside a single process with a single `○` in the menu bar.

| Module | Focus | Where |
| :--- | :--- | :--- |
| **clippo** | Clipboard history (50 items, password managers ignored) | Hub tab `⌘1`, global `⌃⌥V` |
| **doto** | Daily todos, repeat/due tasks, history, focus time per task | Hub tab `⌘2` |
| **pomo** | 25/5 focus timer, live time in the menu bar, day history, linked task | Hub tab `⌘3`, global `⌥⌘P` |
| **noto** | One quick page; `⌘↩` makes it a writo note, `⇧⌘↩` makes a line a doto task | Hub tab `⌘4`, global `⌃⌥N` |
| **writo** | Markdown writing studio with inline images and typewriter mode | Its own window, `⌘5`, global `⌃⌥W` |

`⌘K` (or `⌃⌥K` from anywhere) searches tasks, writo notes, noto and the clipboard at once.

Your existing data is used as is: `~/Library/Application Support/{clippo,doto,pomo,noto,Writo}` and the matching iCloud Drive folders (noto is a plain `noto/noto.md`). The old doto scratch notes are moved into writo once, as ordinary notes.

---

## Images in writo

Paste a screenshot, or drag images in from Finder or Photos. They appear in the text, at the column width, and stay sharp on Retina and non-Retina screens.

- **Still plain Markdown.** An image is a normal line, `![](images/20261221-142233-a1b2.png)`, and the file sits in `Writo/images/` (and `writo/images/` in iCloud Drive). Any Markdown app can open your notes, and nothing is locked in.
- **Looks right at every size.** By default an image fits the column, is never enlarged past its own size, and is never taller than the window, so a portrait photo is always seen whole. Drag the right edge of an image to resize it: it snaps to 25 / 33 / 50 / 66 / 75 / 100 % with a light haptic click, and the choice is saved in the line itself (`"width=50%"`), so it follows the window and other Macs.
- **Native feel.** Click an image to select its line, double-click for Quick Look, right-click for sizes, Show in Finder and Copy Image. Every change can be undone with `⌘Z`.
- **Fast.** Images are decoded off the main thread at the size they are shown, and the caret never waits on them: typing stays about 1 ms per keystroke in a long note with images.

---

## iCloud Drive

- **Live.** o watches its iCloud Drive folders, so a change made on another Mac shows up within seconds, without restarting; it also syncs after the Mac wakes.
- **No silent overwrites.** writo remembers what each note looked like at the last sync. If a note changed on both Macs, you get both: your version keeps the name, the other one arrives as `name-cakisma-<date>.md` and is marked *conflict* in the list.
- **Not downloaded yet.** Notes iCloud has not downloaded are listed dimmed with a cloud icon and fill in on their own.

---

## Why one app

- **Instant start.** Launch reads only small local files. iCloud Drive is mirrored on its own background queue and is never waited on, so a stuck iCloud can no longer freeze the app (this was the main cause of slow starts before).
- **Fast typing in writo.** Typography is applied once when a note opens, not on every keystroke; the note list does not re-render while you type; saves are debounced and written off the main thread. About 1 ms per keystroke in a 30,000-character note.
- **Nothing polls.** No 2-second file polling, no inter-app notifications. The pomo timer wakes once per second only while it runs.
- **Native throughout.** AppKit shell, non-activating panel (copy in clippo, then `⌘V` straight into the app you were in), TextKit editors, native menus. Zero dependencies, ~1 MB binary.
- **Modules talk to each other.** A noto line becomes a task with `⇧⌘↩`; the ring next to a task starts a pomo for it, and the focus time is written back on the task.

---

## Design Principles

- **Less, but better** ([Dieter Rams](https://www.vitsoe.com/us/about/good-design)): Zero web runtimes, zero analytic trackers, zero bloated background daemons. Pure native Swift.
- **Data-Ink Ratio** ([Edward Tufte](https://www.edwardtufte.com/books/)): Every pixel is information. Zero decorative gradients or superfluous chrome.
- **Grid Discipline** ([Massimo Vignelli](https://archive.org/details/thevignellicanon)): Strict typographical geometry. Strictly `#000000`, `#8E8E93`, `#FFFFFF`.
- **Zero Friction** ([Hick's Law](https://doi.org/10.1080/17470215208416600)): Immediate `⌘1`–`⌘4` navigation, sub-millisecond panel appearance, spring-physics micro-feedback.

---

## Keyboard Shortcuts

| Shortcut | Action | Scope |
| :--- | :--- | :--- |
| `⌃⌥O` | Open / close the panel | Global |
| `⌃⌥V` `⌃⌥N` `⌃⌥W` | Open clippo · noto · writo | Global |
| `⌃⌥K` | Search everything | Global |
| `⌥⌘P` | Start / pause pomo | Global |
| `⌘1` `⌘2` `⌘3` `⌘4` | clippo · doto · pomo · noto | Hub |
| `⌘5` | Open writo | Hub |
| `⌘K` | Search everything (`↑` `↓` `return`, `esc`) | Hub |
| `⌘S` | Save everything to iCloud Drive | Hub, writo |
| `⌘,` | Settings menu (theme, pin panel, launch at login) | Hub |
| `esc` | Clear search / close the panel | Hub |
| `↑` `↓` `return`, `1`–`9` | Browse, copy | clippo |
| `space` `1` `2` `⌘R` `H` | Start/pause, focus, rest, reset, history | pomo |
| `⌘↩` | Send the page to writo as a new note | noto |
| `⇧⌘↩` | Turn the line(s) under the cursor into doto tasks | noto |
| `⌘N` `⌘F` `⌘B` `⌘T` `⌘R` | New note, search, sidebar, typewriter mode, rendered preview | writo |
| `⌘⌫` `⌥⌘Z` `⇧⌘L` `⇧⌘⌫` | Archive, undo archive, archive view, delete forever | writo |
| `⌘D` | Cycle theme | writo |
| `⌘V`, drag and drop | Add images | writo |

Every global shortcut can be changed or turned off in the menu, under **Kısayollar** (click a shortcut, then press the new keys).

---

## Installation

### Binary Download
Download **[o.dmg](https://github.com/lowgame/o/releases/latest)**, drag **`o.app`** to `/Applications`, and open.

o is not notarized by Apple (there is no Developer ID behind it yet), so the first launch is blocked: open **System Settings → Privacy & Security** and click **Open Anyway** next to o. Or, after copying it to Applications:

```bash
xattr -dr com.apple.quarantine /Applications/o.app
```

### Build from Source

```bash
git clone https://github.com/lowgame/o.git
cd o
swift test                       # logic tests (OKit)
./Scripts/build_app.sh --install # build, install to /Applications and launch
```

---

## Architecture

- **Platform:** macOS 14.0+ · Swift 5.10 package · zero dependencies
- `Sources/OKit` — pure logic, no UI: data models (same JSON/Markdown formats as the old apps), search and ranking, slugs, `JSONFile`, `TextFile`, `CloudMirror` (serial iCloud queue with a journal for moves/deletes), `CloudWatcher` (FSEvents), `NoteVault` and its sync ledger (three-way conflict detection), `MarkdownImage` (image lines and sizing)
- `Sources/O/App` — menu bar item, hub panel, ⌘K search, main menu, rebindable Carbon global hotkeys
- `Sources/O/{Clippo,Doto,Pomo,Noto,Writo}` — one `@Observable` store and its views per module; `WritoImages.swift` draws images as views laid into space the text reserves, so the file stays plain text
- Development hooks (`DebugHooks.swift`) are inert unless `defaults write com.family-o.hub o.debug -bool true`

---

## Author & License

Created by **Ahmet Kamer** — [@hiimthelowgame](https://x.com/hiimthelowgame) on X · [@lowgame](https://github.com/lowgame) on GitHub.  
Released under the [MIT License](LICENSE).

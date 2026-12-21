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
| **clippo** | Clipboard history (50 items, password managers ignored) | Hub tab `⌘1` |
| **doto** | Daily todos, repeat/due tasks, history, tabbed scratch notes | Hub tab `⌘2` |
| **pomo** | 25/5 focus timer, live time in the menu bar, day history | Hub tab `⌘3`, global `⌥⌘P` |
| **noto** | One quick page in the menu bar; `⌘↩` turns it into a new writo note | Hub tab `⌘4` |
| **writo** | Markdown writing studio with typewriter mode | Its own window, `⌘5` |

Your existing data is used as is: `~/Library/Application Support/{clippo,doto,pomo,noto,Writo}` and the matching iCloud Drive folders (noto is a plain `noto/noto.md`).

---

## Why one app

- **Instant start.** Launch reads only small local files. iCloud Drive is mirrored on its own background queue and is never waited on, so a stuck iCloud can no longer freeze the app (this was the main cause of slow starts before).
- **Fast typing in writo.** Typography is applied once when a note opens, not on every keystroke; the note list does not re-render while you type; saves are debounced and written off the main thread. About 1 ms per keystroke in a 30,000-character note.
- **Nothing polls.** No 2-second file polling, no inter-app notifications. The pomo timer wakes once per second only while it runs.
- **Native throughout.** AppKit shell, non-activating panel (copy in clippo, then `⌘V` straight into the app you were in), TextKit editors, native menus. Zero dependencies, ~1 MB binary.

---

## Design Principles

- **Less, but better** ([Dieter Rams](https://www.vitsoe.com/us/about/good-design)): Zero web runtimes, zero analytic trackers, zero bloated background daemons. Pure native Swift.
- **Data-Ink Ratio** ([Edward Tufte](https://www.edwardtufte.com/books/)): Every pixel is information. Zero decorative gradients or superfluous chrome.
- **Grid Discipline** ([Massimo Vignelli](https://archive.org/details/thevignellicanon)): Strict typographical geometry. Strictly `#000000`, `#8E8E93`, `#FFFFFF`.
- **Zero Friction** ([Hick's Law](https://doi.org/10.1080/17470215208416600)): Immediate `1..4` navigation, sub-millisecond panel appearance, spring-physics micro-feedback.

---

## Keyboard Shortcuts

| Shortcut | Action | Scope |
| :--- | :--- | :--- |
| `⌘1` `⌘2` `⌘3` `⌘4` | clippo · doto · pomo · noto | Hub |
| `⌘5` | Open writo | Hub |
| `⌘S` | Save everything to iCloud Drive | Hub, writo |
| `⌘,` | Settings menu (theme, pin panel, launch at login) | Hub |
| `esc` | Clear search / close the panel | Hub |
| `↑` `↓` `return`, `1`–`9` | Browse, copy | clippo |
| `space` `1` `2` `⌘R` `H` | Start/pause, focus, rest, reset, history | pomo |
| `⌘↩` | Send the page to writo as a new note | noto |
| `⌥⌘P` | Start / pause pomo from anywhere | Global |
| `⌘N` `⌘F` `⌘B` `⌘T` | New note, search, sidebar, typewriter mode | writo |
| `⌘⌫` `⌥⌘Z` `⇧⌘L` `⇧⌘⌫` | Archive, undo archive, archive view, delete forever | writo |
| `⌘D` | Cycle theme | writo |

---

## Installation

### Binary Download
Download **[o.dmg](https://github.com/lowgame/o/releases/latest)**, drag **`o.app`** to `/Applications`, and open.

*(If macOS displays an unnotarized prompt on first launch, right-click `o.app` and choose **Open**).*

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
- `Sources/OKit` — pure logic, no UI: data models (same JSON/Markdown formats as the old apps), search, slugs, `JSONFile`, `TextFile`, `CloudMirror` (serial iCloud queue with a journal for moves/deletes), `NoteVault`
- `Sources/O/App` — menu bar item, hub panel, main menu, Carbon global hotkey
- `Sources/O/{Clippo,Doto,Pomo,Noto,Writo}` — one `@Observable` store and its views per module
- Development hooks (`DebugHooks.swift`) are inert unless `defaults write com.family-o.hub o.debug -bool true`

---

## Author & License

Created by **Ahmet Kamer** — [@hiimthelowgame](https://x.com/hiimthelowgame) on X · [@lowgame](https://github.com/lowgame) on GitHub.  
Released under the [MIT License](LICENSE).

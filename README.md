<div align="center">

# O

### Central Status Bar Hub & Orchestrator for Family O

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

**`o`** is the central command hub for the entire **Family O** suite of minimalist macOS productivity tools: [**clippo**](https://github.com/lowgame/clippo), [**doto**](https://github.com/lowgame/doto), [**pomo**](https://github.com/lowgame/pomo), and [**writo**](https://github.com/lowgame/writo).

Instead of cluttering your macOS menu bar with multiple separate status icons, **`o` replaces them all with a single, elegant `○` glyph**. Through `o`, you gain instantaneous visibility, live telemetry, and one-key control over your entire creative and organizational workflow.

---

## The Family O Suite

Each tool in the Family O ecosystem is crafted with radical essentialism, local-first architecture, and strict achromatic design:

| Product | Focus | Repository |
| :--- | :--- | :--- |
| **clippo** | As minimal as possible clipboard history manager | [github.com/lowgame/clippo](https://github.com/lowgame/clippo) |
| **doto** | Minimalist daily todo, habits & tabbed scratchpad | [github.com/lowgame/doto](https://github.com/lowgame/doto) |
| **pomo** | Fluid, distraction-free Pomodoro focus timer | [github.com/lowgame/pomo](https://github.com/lowgame/pomo) |
| **writo** | Radical essentialism markdown writing studio | [github.com/lowgame/writo](https://github.com/lowgame/writo) |

---

## How It Works

### 1. Dynamic Menu Bar Deduplication
When `o` runs, it communicates with sister applications via native Darwin Distributed Notifications (`DistributedNotificationCenter`):
- `clippo`, `doto`, and `pomo` automatically detect the presence of `o` and dynamically hide their individual menu bar status icons (`statusItem?.isVisible = false`).
- Your menu bar stays clean and quiet with **only `o` visible**.
- If `o` is ever closed, the sister apps immediately detect it and restore their individual status bar items seamlessly.

### 2. Live Telemetry & Quick Launching
Clicking `o` (or pressing its global shortcut) opens a featherweight LiquidGlass panel:
- **Real-Time State:** High-contrast indicator dots display which applications are running or idle.
- **Live Metrics:**
  - `clippo`: Number of active clipboard items stored.
  - `doto`: Count of pending tasks.
  - `pomo`: Active timer mode & focus session state.
  - `writo`: Total markdown notes count.
- **Instant Keyboard Navigation:** Press `1`, `2`, `3`, or `4` to summon the respective app instantly.

### 3. Unified iCloud Backup (`⌘S`)
Pressing `⌘S` inside `o` (or clicking the cloud icon):
- Broadcasts a synchronized flush event (`family.o.saveAll`) to all running applications.
- Synchronizes offline application vaults directly into iCloud Drive (`~/Library/Mobile Documents/com~apple~CloudDocs/`).
- Displays a coordinated spring-physics micro-HUD (`all saved to icloud`) confirmation overlay.

### 4. Coordinated Lifecycle Control
- **Launch All / Quit All:** Start or terminate the entire Family O ecosystem with a single click.
- **Launch at Login:** Native macOS 13+ Service Management API (`SMAppService.mainApp`) integration ensures `o` is ready upon login.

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
| `1` | Open / Toggle **clippo** panel | In `o` |
| `2` | Open / Toggle **doto** panel | In `o` |
| `3` | Open / Toggle **pomo** panel | In `o` |
| `4` | Bring **writo** to front | In `o` |
| `⌘S` | Backup all Family O apps to iCloud Drive | In `o` |
| `esc` | Dismiss `o` hub panel | In `o` |
| `⌘Q` | Quit `o` (restores individual menu bar icons) | In `o` |

---

## Installation

### Binary Download
Download **[o.dmg](https://github.com/lowgame/o/releases/latest)**, drag **`o.app`** to `/Applications`, and open.

*(If macOS displays an unnotarized prompt on first launch, right-click `o.app` and choose **Open**).*

### Build from Source

```bash
git clone https://github.com/lowgame/o.git
cd o
./Scripts/create_dmg.sh
```

---

## Architecture & Tech Stack

- **Platform:** macOS 14.0+ (Apple Silicon & Intel)
- **Language:** Swift 5.9+
- **Frameworks:** SwiftUI, AppKit, CoreGraphics, ServiceManagement
- **IPC:** `DistributedNotificationCenter` (zero network overhead, zero port binding)
- **Binary Size:** Under 1 MB

---

## Author & License

Created by **Ahmet Kamer** — [@hiimthelowgame](https://x.com/hiimthelowgame) on X · [@lowgame](https://github.com/lowgame) on GitHub.  
Released under the [MIT License](LICENSE).

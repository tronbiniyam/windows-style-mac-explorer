# Windows Style Mac Explorer (v2.0)

<p align="center">
  <img src="packaging/icon_master.png" width="140" alt="Windows Style Mac Explorer Icon" />
</p>

A fast, **100% native macOS File Explorer** (Swift, SwiftUI & AppKit — zero Electron, zero third-party dependencies, zero telemetry) that brings the **Windows 10/11 File Explorer** layout and workflow to Mac, combined with the best power features of **macOS Finder**.

![Windows Style Mac Explorer walkthrough](assets/demo.gif)

---

## Highlights & Features

### Windows Explorer Experience
- **Full Expandable Folder Tree Sidebar:** Lazy-loaded hierarchical tree lets you expand any nested subfolder infinitely deep, with tree guide lines, drag-and-drop onto tree folders, and live auto-refresh.
- **"This PC" Dashboard:** Displays system folders plus **Devices and Drives** with live **Windows storage capacity meters** (`XX GB free of YY GB`, `%` used, low-space alert coloring) and one-click **Eject** for removable volumes.
- **5-Tab Fluent Ribbon (`File`, `Home`, `Share & Zip`, `View`, `Power Tools`):** Collapsible Windows Ribbon with tactile hover cards, full-color icons, and native dropdown menus.
- **Multi-Tab Browsing & Dual-Pane Split (`⌘T`, `⌘D`):** Browser-style tabs in every pane plus optional side-by-side **Dual-Pane Commander** mode with **Copy → Other Pane** and **Move → Other Pane**.
- **Clickable Breadcrumb & Direct-Input Address Bar:** Click any breadcrumb segment to jump up, or click the edit icon / `⇧⌘G` to type or paste any POSIX path (`~/Downloads`, `/etc`, `This PC`).
- **Real Cut & Paste (`⌘X` / `⌘V`) + New File Templates:** Dimmed cut items, move-on-paste, create shortcuts (symlinks), and instant **New File** templates (`.txt`, `.md`, `.json`, `.py`, `.sh`, `.html`, or custom filenames).

### macOS Finder Power Features Included
- **5 View Modes (`⌘1`–`⌘4`):**
  1. **Details Table** (sortable Name, Date Modified, Type, Size, POSIX Permissions, optional item checkboxes)
  2. **Large Icons** & **Medium Icons** (async `QuickLookThumbnailing` previews for images, PDFs, and videos)
  3. **Finder Miller Columns** (cascading multi-column browser with live rightmost file inspector)
  4. **Windows Tiles** (thumbnail + kind + file size cards)
- **Native Full-Color "Open With" & Finder Color Tags:** Auto-discovers compatible installed macOS applications with their real `16×16` app icons, plus 7 **macOS Finder Color Tags** (`Red`, `Orange`, `Yellow`, `Green`, `Blue`, `Purple`, `Gray`) synced directly via filesystem `xattr`s.
- **Quick Look (`Space`) & Side Panes:** Press `Space` for macOS's native floating Quick Look window, or dock the **Preview Pane** or **Details Inspector Pane** on the right.
- **`.app` Package Support:** Double-click `.app` bundles to launch them, or right-click → **Show Package Contents** to browse inside `Contents/`.

### Built-In Power Tools & Real-Time Watcher
- **Real-Time Filesystem Watcher (`kqueue` + `FSEvents`):** Files and folders created, modified, resized, or deleted by external apps (browsers, Terminal, Git, editors) appear and update automatically within ~0.1s without manual refresh.
- **Archive Create & Extract:** Compress to `.zip`, `.tar.gz`, or `.tar`, and **Extract Here** or **Extract to Subfolder** safely without shell interpolation.
- **Batch Rename (`F2` on multiple items):** Find & Replace, Add Prefix/Suffix, Numbered Sequence (`001, 002...`), and Case Conversion with live preview.
- **Permissions (`chmod`), Lock (`uchg`) & `CryptoKit` Checksums:** Interactive Read/Write/Execute permission matrix (`0755`, `0644`, `0600`), Finder Immutable Lock toggle, recursive folder size calculator, and built-in `MD5`, `SHA-1`, and `SHA-256` hash verifier.
- **Deep Subfolder Search & Type Filters:** Search current directory or recursively across all subfolders, filtered by `Folders`, `Documents`, `Images`, `Code & Text`, `Audio & Video`, or `Archives`.

---

## Requirements

- **macOS 13.0 (Ventura) or later** (Apple Silicon & Intel)
- **Xcode** *or* **Apple Command Line Tools** (`xcode-select --install` — works out of the box with Swift 5.8+ without needing full Xcode!)

---

## Build & Install

### Build and install directly to `/Applications`

```bash
git clone https://github.com/tronbiniyam/windows-style-mac-explorer.git
cd windows-style-mac-explorer
./scripts/build-app.sh /Applications
open "/Applications/Windows Style Mac Explorer.app"
```

### Build a standalone `.app` bundle into `./dist`

```bash
./scripts/build-app.sh
open "dist/Windows Style Mac Explorer.app"
```

### Run the 82-check automated test suite

```bash
chmod +x scripts/run-tests.sh
./scripts/run-tests.sh
```

---

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘T` / `⌘W` | New Tab / Close Tab |
| `⌘D` | Toggle Dual-Pane Split View |
| `⇧⌘N` | New Folder |
| `Return` | Open Selected Folder or File |
| `Space` | Native macOS Quick Look Preview |
| `F2` | Rename (or Batch Rename when multiple items selected) |
| `⌘X`, `⌘C`, `⌘V` | Cut, Copy, and Paste |
| `⌥⌘V` | Move Copied Items Here (Finder Move-Paste) |
| `⇧⌘D` | Duplicate Selected Items |
| `⌘I` | Properties / Permissions / Checksums |
| `⌘1` / `⌘2` / `⌘3` / `⌘4` | Large Icons / Details / Columns / Tiles View |
| `⇧⌘.` | Show / Hide Hidden Dotfiles |
| `⇧⌘G` | Go to Folder Path |
| `⌘[` / `⌘]` / `⌘↑` | Back / Forward / Enclosing Folder |
| `⌘R` | Refresh |
| `Delete` / `⌥⌘Delete` | Move to Trash / Delete Permanently |

---

## Privacy & Security

- **100% Offline & Local:** Zero network entitlements, zero analytics/telemetry, and zero third-party Swift packages.
- **Safe Subprocess Execution:** Archive operations call `/usr/bin/zip`, `/usr/bin/tar`, and `/usr/bin/ditto` directly via `Foundation.Process` with `--` argument guards (no `sh -c` shell execution).

## Credits & License

Originally inspired by and forked from [rnjsxodyd90/windows-style-mac-explorer](https://github.com/rnjsxodyd90/windows-style-mac-explorer), expanded into a full multi-module Windows 10/11 + macOS Finder hybrid explorer.

Released under the [MIT License](LICENSE).

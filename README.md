# Windows Style Mac Explorer (v2.2)

<p align="center">
  <img src="packaging/icon_master.png" width="136" alt="Windows Style Mac Explorer App Icon" />
</p>

<p align="center">
  <strong>A fast, 100% native Windows 10/11-style File Explorer for macOS — supercharged with macOS Finder power features.</strong><br/>
  Built with pure Swift, SwiftUI &amp; AppKit • Universal Binary (Apple Silicon &amp; Intel) • Zero Electron • Zero Telemetry • MIT Open Source
</p>

---

## Current v2.0 Screenshots

### 1. Fluent Ribbon, Expandable Folder Tree, Multi-Tabs & Details Inspector
![Details View, Expandable Folder Tree, Fluent Ribbon, and Details Inspector](assets/screenshot-details-overview.png)

### 2. "This PC" Overview & Drive Storage Capacity Meters
![This PC Dashboard with System Folders and Drive Capacity Bars](assets/screenshot-this-pc.png)

### 3. Dark Mode + Dual-Pane Commander (Windows Tiles + macOS Finder Miller Columns)
![Dark Mode Dual-Pane Split with Windows Tiles and Finder Miller Columns](assets/screenshot-dual-pane-views.png)

### 4. Built-In Power Tools: Batch Rename, POSIX Permissions & Checksums
![Batch Rename Live Preview and Properties Permissions Checksums Inspector](assets/screenshot-power-tools.png)

---

## What the Current Version (v2.2) Includes

### Windows Explorer Experience
- **Full Expandable Folder Tree Sidebar:** Lazy-loaded recursive directory tree lets you expand any subfolder infinitely deep, with tree guide lines, drag-and-drop onto tree nodes, and live subfolder auto-refresh without collapsing open branches.
- **"This PC" Dashboard:** Quick folders plus **Devices and Drives** cards with Windows-style storage capacity meters (`XX GB free of YY GB`, `%` used, low-space alert coloring) and one-click **Eject** for removable drives.
- **5-Tab Fluent Ribbon (`File`, `Home`, `Share & Zip`, `View`, `Power Tools`):** Collapsible Windows Ribbon with interactive hover cards and native popup menus.
- **Multi-Tab Browsing (`⌘T`) & Dual-Pane Split (`⌘D`):** Browser-style tabs in each pane plus side-by-side **Dual-Pane Commander** mode with **Copy → Other Pane** and **Move → Other Pane**.
- **Breadcrumb & Direct-Input Address Bar:** Clickable path chips or direct path typing (`~/Downloads`, `/etc`, `This PC`, `⇧⌘G`).
- **Real Cut & Paste (`⌘X` / `⌘V`) + 6 New File Templates:** Dimmed cut items, real move-on-paste, create shortcuts (symlinks), and one-click creation of `.txt`, `.md`, `.json`, `.py`, `.sh`, `.html`, or custom files.

### macOS Finder Power Features
- **5 View Modes (`⌘1`–`⌘4`):**
  1. **Details Table** (sortable Name, Date Modified, Type, Size, POSIX Permissions + optional Windows item checkboxes)
  2. **Large Icons** & **Medium Icons** (async `QuickLookThumbnailing` previews for images, PDFs, and videos)
  3. **Finder Miller Columns** (cascading multi-column browser with live file inspector)
  4. **Windows Tiles** (thumbnail + file type + size cards)
- **Native Full-Color "Open With" & Finder Color Tags:** Auto-discovers installed macOS apps with their real `16×16` icons, plus all 7 **macOS Finder Color Tags** (`Red`, `Orange`, `Yellow`, `Green`, `Blue`, `Purple`, `Gray`) persisted directly to filesystem `xattr`s.
- **Quick Look (`Space`) & `.app` Package Support:** Press `Space` for macOS's floating Quick Look preview (or dock the **Preview** / **Details** pane), double-click `.app` bundles to launch, or right-click → **Show Package Contents**.

### Resumable iPhone & Storage Copier, Undo/Redo Journal, Transfer Queue & Power Tools
- **Resumable iPhone / iPad & External Storage Copier (`⇧⌘I`):**
  - **Direct USB iPhone & iPad Discovery (`ImageCaptureCore`) + Folder/Drive Mode:** Plug in your iPhone/iPad via USB cable (or pick any source folder/drive) and copy thousands of photos, 4K `.MOV`/`.MP4` videos, `RAW` files, and documents directly to your Mac or an external SSD/USB/HDD — bypassing clunky Finder/Photos imports.
  - **Two-Level Auto-Resume (Never Starts Over!):**
    1. *Whole-file instant skip:* Already-copied files matching exact byte sizes on the destination drive are skipped in `0ms`.
    2. *Mid-file exact byte-offset `.explorer.part` resume:* Large multi-gigabyte 4K videos stream in `2 MB` chunks to `<filename>.explorer.part` (flushed to disk every `8 MB`) alongside a persistent `.explorer-copy-resume.json` manifest. If your Lightning/USB-C cable disconnects, external drive unplugs, or Mac restarts at `3.4 GB` of a `5 GB` video, reconnecting **resumes straight from byte `3.4 GB`** instead of restarting from `0%`!
  - **Live Progress, `MB/s` Graph & Auto Date Organization:** Real-time per-file & batch progress bars, `MB/s` throughput graph, ETA, media filters (*New / Incomplete Only*, *Videos Only*, *Photos & RAW Only*, *All Files*), and optional date subfolder organization (`Keep Folder Structure`, `By Month 2026-12`, or `By Year/Month 2026/12`).
- **Multi-Step Undo & Redo Journal (`⌘Z` / `⇧⌘Z` / `⌘Y`):** Full reversible operation history across Move, Copy, Duplicate, Rename, Batch Rename, New Folder/File, Symlinks, Finder Color Tags, `chmod` Permissions/Lock, **restoring deleted items from Trash**, and even **restoring Replaced files**!
- **Floating Transfer Queue & `MB/s` Throughput Graph:** 1 MB chunked streaming copy/move engine with real-time **`MB/s` area sparkline graph**, peak speed, ETA, mid-file **Pause / Resume**, and multi-job queue management.
- **Smart Conflict Dialog (`Replace` / `Skip` / `Keep Both` / `Compare`):** Side-by-side *Newer* / *Larger* badges plus one-click **`SHA-256` & inline `+/-` text diff comparison** before overwriting, with *"Apply to remaining conflicts"* support.
- **Verified Checksum Copies (`SHA-256`):** Toggle **Verified Copy** in the Ribbon or Transfer Queue to verify every copied file bit-for-bit on disk via `SHA-256` readback.
- **Real-Time Filesystem Watcher (`kqueue` + `FSEvents`):** External downloads, Terminal/Git edits, file size updates, and new folders appear automatically in ~0.1s without manual refresh.
- **Archive Create & Extract:** Compress to `.zip`, `.tar.gz`, or `.tar`, and **Extract Here** or **Extract to Subfolder** safely without shell string interpolation.
- **4-Mode Batch Rename (`F2`):** Find & Replace, Prefix/Suffix, Numbered Sequence (`001, 002...`), and Case Conversion with live preview.
- **Permissions (`chmod`), Lock (`uchg`) & `CryptoKit` Checksums:** Interactive Read/Write/Execute matrix (`0755`, `0644`, `0600`), Finder Immutable Lock toggle, recursive folder size calculator, and `MD5` / `SHA-1` / `SHA-256` hash verifier.
- **Deep Recursive Search & Type Filters:** Search current folder or all subfolders, filtered by `Folders`, `Documents`, `Images`, `Code & Text`, `Audio & Video`, or `Archives`.

---

## Quick Download or Build from Source

### Option A: Download Prebuilt Universal App (macOS 13.0+, Apple Silicon & Intel)
1. Download **`Windows-Style-Mac-Explorer-v2.2.0-macOS-Universal.zip`** from the **[Latest GitHub Release](https://github.com/tronbiniyam/windows-style-mac-explorer/releases/latest)**.
2. Unzip and move **`Windows Style Mac Explorer.app`** into `/Applications`.
3. *(First launch of unsigned open-source app)* Right-click the app → **Open** (or run `xattr -dr com.apple.quarantine "/Applications/Windows Style Mac Explorer.app"`).

### Option B: Build from Source (Works with Xcode *or* Command Line Tools Alone!)

```bash
git clone https://github.com/tronbiniyam/windows-style-mac-explorer.git
cd windows-style-mac-explorer
./scripts/build-app.sh /Applications
open "/Applications/Windows Style Mac Explorer.app"
```

Run the 14-suite automated test suite:

```bash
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
| `⌘Z` / `⇧⌘Z` / `⌘Y` | Multi-Step Undo / Redo / Open Operation Journal |
| `⌘X`, `⌘C`, `⌘V` | Cut, Copy, and Paste |
| `⌥⌘V` | Move Copied Items Here (Finder Move-Paste) |
| `⇧⌘D` | Duplicate Selected Items |
| `⇧⌘I` | Open Resumable iPhone & Storage Copier |
| `⌘I` | Properties / Permissions / Checksums |
| `⌘1` / `⌘2` / `⌘3` / `⌘4` | Large Icons / Details / Columns / Tiles View |
| `⇧⌘.` | Show / Hide Hidden Dotfiles |
| `⇧⌘G` | Go to Folder Path |
| `⌘[` / `⌘]` / `⌘↑` | Back / Forward / Enclosing Folder |
| `⌘R` | Refresh |
| `Delete` / `⌥⌘Delete` | Move to Trash / Delete Permanently |

---

## Roadmap & Ideas for Contributors

We welcome developers worldwide to contribute new features and advanced modules! See **[ROADMAP.md](ROADMAP.md)** for the full specification and **[CONTRIBUTING.md](CONTRIBUTING.md)** for the codebase architecture guide.

| Area | Planned Features & Advanced Contributor Projects |
| --- | --- |
| **Virtual Archive Folders** | Browse inside `.zip`, `.7z`, `.tar.gz`, `.dmg`, and `.iso` like normal folders without full extraction; drag single files out |
| **Cloud & Network VFS** | Pluggable `FileSystemProvider` for built-in **SFTP / SSH**, **FTP**, **SMB / NAS discovery**, WebDAV, S3/R2 buckets & iCloud sync controls |
| **Git & Developer Tools** | TortoiseGit-style status icon badges (`Modified`, `Staged`, `Untracked`), branch indicator pill, inline Git diff & right-click Git menu |
| **Storage & Duplicates** | Interactive WinDirStat / DaisyDisk-style disk treemap visualizer, streaming `SHA-256` duplicate file finder & `node_modules` cache cleaner |
| **Terminal & Plugins** | Docked bottom `zsh` PTY terminal auto-synced with active folder, `⌘K` fuzzy Command Palette & user Quick-Action scripts/plugins |
| **Viewers & Folder Sync** | Side-by-side **Two-Way Folder Compare & Sync**, inline code/Markdown quick editor, binary Hex viewer, SQLite/CSV preview & EXIF scrubber |
| **Full-Text Search** | Search text *inside* PDFs, code, and documents (`PDFKit` / Spotlight), regex & `size:>10MB ext:pdf` queries, and saved Smart Folders |
| **Skins & System Hooks** | Switchable **Windows 11 Command Bar** / **Windows 10 Ribbon** / **Classic** modes, saved tab workspaces, `Ctrl` keymap option, Homebrew Cask & 20+ language translations |

---

## Credits & License

Originally inspired by and forked from [rnjsxodyd90/windows-style-mac-explorer](https://github.com/rnjsxodyd90/windows-style-mac-explorer), expanded into a full multi-module Windows 10/11 + macOS Finder hybrid explorer.

Released under the [MIT License](LICENSE).

# Roadmap & Contributor Feature Ideas

Welcome contributors! **Windows Style Mac Explorer** aims to be the ultimate free, open-source, 100% native file manager for macOS — uniting the clarity and habits of **Windows File Explorer** with the best power features of **macOS Finder** and orthodox dual-pane commanders.

Below is a curated catalog of **features and advanced engineering projects** you can pick up and contribute. Feel free to claim any item by opening an Issue or Pull Request, or propose something entirely new!

---

## 1. Good First Issues (Quick Wins)

- [ ] **Extra-Large & Small List View Modes:** Add `Extra Large Icons (128pt)` and compact `List` view modes alongside the existing 5 views in `ContentViews.swift`.
- [ ] **Keyboard Arrow & Type-Ahead Navigation in Icon/Tile Grids:** Support full `↑`/`↓`/`←`/`→` grid traversal and typing the first few letters of a filename to jump selection immediately.
- [ ] **Address Bar Path Auto-Completion:** Show a live dropdown of matching child folders while typing a path in `AddressBarView` (`Tab` to autocomplete).
- [ ] **Recent Files & Frequent Folders Virtual View:** Add a *Recent* section under *Quick access* showing recently opened/modified files.
- [ ] **Customizable Date & Size Formats:** Toggle between relative dates (*Today, 2:15 PM*) and ISO timestamps (`2026-12-31 14:15:02`), and between exact byte counts, decimal (`MB`/`GB`), and binary (`MiB`/`GiB`).
- [ ] **Trash View & Restore Original Location:** Browse `~/.Trash` with an *Empty Trash* ribbon action and *Put Back* restoration.
- [ ] **Column Width & Sort Persistence Per Folder:** Remember per-directory view mode (`Details`, `Icons`, `Columns`, `Tiles`) and sort order.

---

## 2. Undo / Redo Stack & Advanced Transfer Queue Manager (Shipped in v2.1!)

- [x] **Multi-Step Undo & Redo (`⌘Z` / `⇧⌘Z`):** Reversible operation journal (`UndoRedoJournal`) covering Move, Copy, Duplicate, Rename, Batch Rename, New Folder/File, Shortcuts, Finder Color Tags, POSIX Permissions/Lock, Move to Trash, and even restoring overwritten *Replaced* files from Trash!
- [x] **Visual Transfer Queue Window (Pause / Resume / Throughput Graph):** Floating Windows 10/11-style *Transfer Queue* overlay with live `MB/s` throughput area graph, peak speed, ETA, mid-file chunked pause/resume, and multi-job queue management.
- [x] **Smart Conflict Resolution Dialog:** Interactive *Replace*, *Skip*, *Keep Both*, and inline *Compare (`SHA-256` Hash & `+/-` Text Diff)* dialog with *"Apply to remaining conflicts"* batch toggle.
- [x] **Verified Copy Mode (Checksum Integrity):** Post-copy `SHA-256` disk readback verification (`Verify SHA-256` toggle in Ribbon, Menu Bar & Transfer Queue).
- [x] **Resumable iPhone / iPad & External Storage Copier (Shipped in v2.2!):** Direct USB `ImageCaptureCore` iPhone/iPad + Folder-to-Drive copier with live `MB/s` throughput graph, whole-file instant skip, mid-file `2 MB` chunked `.explorer.part` byte-offset resume, persistent `.explorer-copy-resume.json` manifest, auto-resume on USB/drive reconnect, and automatic `YYYY-MM` / `YYYY/MM` folder organization.

---

## 3. Virtual Archive Browsing (Zero-Extract Archive Folders)

- [ ] **Browse Inside Archives Like Normal Folders:** Double-click `.zip`, `.tar`, `.tar.gz`, `.7z`, `.xz`, `.dmg`, or `.iso` files to navigate their internal directory tree directly inside the Explorer pane (just like Windows Explorer `.zip` folders) without extracting the entire archive first.
- [ ] **Selective Single-File Drag-Out & Add-to-Archive:** Drag one file out of a huge `.zip`/`.tar.gz` to extract just that entry, or drop a file onto an archive to append it.
- [ ] **Password-Protected Archive Support:** Prompt securely for encryption passphrases when creating or opening encrypted `.zip` / `.7z` archives.

---

## 4. Network, Cloud & Remote Protocols (Virtual File System Layer)

- [ ] **Pluggable VFS (`FileSystemProvider` Protocol):** Abstract `ExplorerPane` directory listing/reading/writing behind an async `FileSystemProvider` interface so local disks, archives, and remote servers share tabs, dual-pane transfers, and batch tools seamlessly.
- [ ] **Built-In SFTP / SSH & FTP/FTPS Client:** Connect to remote Linux/macOS servers directly from the Address Bar (`sftp://user@host/var/www`) with SSH key / Keychain auth and drag-and-drop uploads.
- [ ] **SMB / NFS Network Share Browser ("Network" in Sidebar):** Auto-discover Bonjour/mDNS LAN shares (Windows PCs, NAS devices, Time Capsules) under a **Network** sidebar node and mount shares in one click.
- [ ] **Cloud Object Storage & Sync Badges:** Native S3 / Cloudflare R2 / Google Cloud Storage bucket browser, plus iCloud Drive download/cloud-evict (`brctl download` / `brctl evict`) context menu actions and sync status badges.

---

## 5. Git & Developer Source-Control Integration

- [ ] **TortoiseGit-Style File & Folder Status Overlays:** Display subtle corner badges on files and folders inside Git repositories (`✓` Clean, `✎` Modified, `+` Staged, `?` Untracked, `!` Conflict, `◌` Ignored).
- [ ] **Status Bar Git Branch & Sync Pill:** Show the active Git branch (`main ↑1 ↓0`) in `ExplorerStatusBar` with quick branch switching.
- [ ] **Right-Click Git Context Submenu:** *Stage / Unstage*, *Discard Changes*, *View File History*, *Copy GitHub Permalink*, and *Open Repo in GitHub Desktop / Terminal*.
- [ ] **Inline Git Diff in Preview Pane:** When selecting a modified tracked file, allow toggling between raw file preview and unified/split Git diff.

---

## 6. Disk Usage Visualizer & Duplicate File Cleaner

- [ ] **Interactive Storage Treemap / Sunburst Analyzer:** Built-in WinDirStat / DaisyDisk-style visual disk space map for any folder or drive, letting users spot multi-gigabyte cache/build folders (`node_modules`, `.build`, `DerivedData`) and trash them immediately.
- [ ] **Fast Duplicate File Finder:** Multi-stage duplicate scanner (group by exact file size → first/last 4 KB hash → full `SHA-256` hash) with smart selection rules (*Keep newest*, *Keep shortest path*).
- [ ] **Project Artifact & Empty-Folder Cleaner:** One-click developer cleanup tool to locate stale build caches and empty directories.

---

## 7. Integrated Terminal, Command Palette & Plugin System

- [ ] **Docked Bottom Terminal Panel (`⌃\``):** Toggleable embedded `zsh` pseudo-terminal (`PTY`) docked below the file table that automatically `cd`s as you navigate folders (and vice-versa!).
- [ ] **Command Palette & Fuzzy Jump (`⌘K` / `⌘P`):** VS Code-style floating overlay to fuzzy-jump to any folder, tab, pinned path, or Ribbon command from the keyboard.
- [ ] **Custom User Actions & Extension Scripts:** Allow users to drop `.sh`, `.py`, `.applescript`, or macOS **Shortcuts** workflows into `~/Library/Application Support/WindowsStyleMacExplorer/Scripts/` to appear automatically in the Ribbon and Right-Click menu with selected file paths passed as arguments.

---

## 8. Advanced Built-In Viewers, Quick Editors & Folder Sync

- [ ] **Folder Compare & Two-Way Directory Sync (WinMerge / Beyond Compare Style):** In **Dual-Pane** mode, highlight missing, newer, and byte-different files across Left vs. Right panes and synchronize one-way or two-way with a preview summary.
- [ ] **Built-In Syntax-Highlighted Text/Code Quick Editor & Markdown Renderer:** Edit config files (`.json`, `.yaml`, `.env`, `.sh`, `.md`) directly in the right-hand Preview Pane with save support.
- [ ] **Binary Hex Inspector & Mach-O / Info.plist Viewer:** Inspect raw hex/ASCII offsets, app bundle `Info.plist` keys, code-signing entitlements, and linked dylibs right inside Properties!
- [ ] **Structured Data & Media Inspectors:** Interactive table preview for `.csv`, `.tsv`, `.json`, and `.sqlite` databases; EXIF/GPS camera metadata viewer & privacy scrubber for photos; waveform scrubber for audio files.

---

## 9. Full-Text Content Search, Smart Folders & Metadata

- [ ] **Search Inside File Contents (Grep / Spotlight):** Extend `ExplorerPane` deep search to match text *inside* source code, Markdown, PDFs (`PDFKit`), and documents — displaying matching line snippets!
- [ ] **Regex & Boolean Query Syntax:** Support queries like `ext:pdf size:>10MB modified:thisweek tag:red`.
- [ ] **Saved Searches / Smart Folders:** Save any filter/search combination to the sidebar as a live-updating Smart Folder.
- [ ] **Extended Attributes (`xattr`) & Quarantine Manager:** View, edit, and clear macOS extended attributes (such as `com.apple.quarantine` on downloaded tools) safely inside the Properties Security tab.

---

## 10. Themes, Classic Windows Skins & Workspace Sessions

- [ ] **Switchable Explorer Layouts:** Let users pick their favorite era in Settings:
  - **Windows 11 Mode** (streamlined single-row Command Bar + Mica translucent header)
  - **Windows 10 Mode** (full multi-tab Ribbon — current default)
  - **Classic / Compact Mode** (ultra-dense toolbar for small laptop screens)
- [ ] **Saved Workspace Sessions:** Save and restore named multi-tab / dual-pane layouts (e.g., *Web Dev Workspace*, *Photo Editing*, *Server Release*).
- [ ] **Windows `Ctrl` Shortcut Compatibility Toggle:** Optional mode inside the app window mapping `Ctrl+C`/`Ctrl+X`/`Ctrl+V`/`Ctrl+A`/`Ctrl+Z`/`Alt+↑` alongside macOS `⌘` shortcuts for recent Windows switchers.

---

## 11. macOS System Integrations & Extensions

- [ ] **1-Click Default File Viewer (`NSFileViewer`) Toggle & AppleEvent Reveal Handler:** Optional toggle in Preferences to register/unregister as macOS's `NSFileViewer` (for *"Show in Folder"* actions) while keeping Finder fallback safe.
- [ ] **macOS Services, Share Extension & Menu Bar Drop-Down Mode:** Global hotkey (*Quake-style* visor window) to summon Explorer instantly on any Space or external monitor.

---

## 12. Packaging, CI/CD, Accessibility & Localization (`i18n`)

- [ ] **Homebrew Cask Formula:** Publish a Homebrew Tap (`brew install --cask ...`) for 1-command installs and upgrades.
- [ ] **Automated Release DMG Builder:** GitHub Actions workflow packaging Universal `.dmg` installers with drag-to-`/Applications` backdrop on every tagged release.
- [ ] **Multi-Language Localization (`String Catalogs`):** Translate UI strings into Spanish, French, German, Japanese, Korean, Chinese, Arabic, Portuguese, Hindi, and Amharic.
- [ ] **Full VoiceOver & Keyboard-Only Accessibility Pass:** Ensure every Ribbon control, tree disclosure button, and split pane divider has complete Accessibility labels and focus rings.


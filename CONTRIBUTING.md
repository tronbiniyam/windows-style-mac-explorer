# Contributing to Windows Style Mac Explorer

Thank you for your interest in contributing! Every improvement — from a 5-line UX polish to a full SFTP client or virtual archive browser — helps Mac users around the world enjoy a fast, free, Windows-style File Explorer.

Check out **[ROADMAP.md](ROADMAP.md)** for dozens of ready-to-build feature and advanced architecture ideas!

---

## Project Principles

1. **100% Native & Lightweight:** Built with Apple's native frameworks (`SwiftUI`, `AppKit`, `ImageCaptureCore`, `QuickLookUI`, `QuickLookThumbnailing`, `CryptoKit`, `CoreServices`). Avoid heavy web runtimes or unnecessary external dependencies unless there is a compelling reason.
2. **macOS 13.0+ & Command Line Tools Friendly:** Keep compatibility with **macOS 13 (Ventura) and later**, and ensure `./scripts/build-app.sh` and `./scripts/run-tests.sh` work even on Macs that only have **Apple Command Line Tools** installed (without requiring a 30 GB full Xcode install).
3. **Security & Privacy First:**
   - Never add telemetry, analytics, or unrequested network calls.
   - Never invoke `/bin/sh -c` with user-controlled filenames — always pass argument arrays directly to `Foundation.Process` with `"--"` flag terminators.
   - Never commit personal home-directory paths, local signing keys (`*.p12`, `*.pem`), or personal data in screenshots.

---

## Codebase Architecture (`Sources/FileExplorer/`)

| File | Responsibility |
| --- | --- |
| `FileExplorer.swift` | `@main` app entry point, `AppDelegate` external folder opener, main window split layout, and macOS menu bar keyboard shortcuts |
| `Models.swift` | `FileItem`, `VolumeInfo`, `FinderTag`, view/sort/filter enums, Fluent theme gradients, `CryptoKit` checksums, `Open With` app discovery, and async `QuickLookThumbnailing` cache |
| `DirectoryWatcher.swift` | Thread-safe real-time filesystem watcher combining kernel `kqueue` (`DispatchSourceFileSystemObject`) and `CoreServices` `FSEventStream` with burst debouncing |
| `ExplorerState.swift` | `ExplorerPane` (tabs, history, sorting, grouping, deep search, live reload) and `WorkspaceModel` (dual-pane coordination, async copy/move/duplicate/symlink, `.zip`/`.tar.gz` compress & extract, batch rename, tags, `chmod` permissions) |
| `FolderTree.swift` | Lazy-loaded recursive `FolderTreeNode` model and left sidebar `NavigationPane` (Quick Access, This PC, expandable folder trees, removable volume eject, Finder Tags) |
| `NativeMenus.swift` | Native AppKit `NSMenu` builders (`16×16` full-color app icons for *Open With*, colored tag dots, right-click anchor system, and Ribbon popup buttons) |
| `RibbonAndBars.swift` | 5-tab Windows Fluent Ribbon (`File`, `Home`, `Share & Zip`, `View`, `Power Tools`), rounded browser tab bar, breadcrumb/direct-input address bar, search filter bar, and frosted status bar |
| `ContentViews.swift` | *This PC* storage dashboard, *Details* sortable table, *Large/Medium Icons* thumbnail grids, *Windows Tiles* view, and *macOS Finder Miller Columns* view |
| `Dialogs.swift` | *Properties / Permissions / Checksums* inspector sheet, 4-mode *Batch Rename* modal with live preview, docked *Preview Pane*, and *Details Inspector Pane* |
| `TransferAndUndoEngine.swift` | Multi-step `UndoRedoJournal` (`⌘Z` / `⇧⌘Z`), chunked 1 MB streaming `TransferQueueManager` with `TransferControlGate` pause/resume, post-write `SHA-256` Verified Copy, and `FileConflictPrompt` SHA-256/text-diff comparator |
| `TransferAndConflictViews.swift` | Floating Windows 10/11 *Transfer Queue* card with live `MB/s` `ThroughputSparklineView`, *Smart Conflict Resolution* dialog (*Replace / Skip / Keep Both / Compare*), and *Operation Journal* history viewer |
| `IPhoneAndResumableCopier.swift` | Native `ImageCaptureCore` USB iPhone/iPad device browser (`ConnectedIOSDevice`) and two-level resumable copy engine (`ResumableDeviceCopierManager`) with mid-file `.explorer.part` byte-offset resume, `.explorer-copy-resume.json` session persistence, and auto-resume on cable/drive reconnect |
| `IPhoneCopierViews.swift` | Full *iPhone & Storage Resumable Copier* dashboard (`IPhoneCopierDashboardView`) with USB device/folder selector, mounted storage drive chips, free-space validation, date organization & media filters, live `MB/s` graph, and browsable file catalog with *Already Copied* / *Resumable (.part)* status pills |

---

## Local Development Workflow

### 1. Build & Run Locally

```bash
./scripts/build-app.sh
open "dist/Windows Style Mac Explorer.app"
```

### 2. Run the Automated Test Suite (14 Suites)

Before opening a Pull Request, run the end-to-end test runner and add checks for your new feature in `Tests/run_feature_tests.swift`:

```bash
./scripts/run-tests.sh
```

### 3. Submitting a Pull Request

1. Fork the repository and create a feature branch (`git checkout -b feat/your-feature-name`).
2. Keep commits focused and verify `./scripts/run-tests.sh` passes with `0` failures.
3. If your change updates the UI, attach a clean screenshot (using sample/demo folders with no personal info).
4. Open a Pull Request against `main` describing what you built!

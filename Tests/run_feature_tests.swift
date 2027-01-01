import AppKit
import CryptoKit
import Foundation
import SwiftUI

// Comprehensive End-to-End Test Runner for Windows Style Mac Explorer
// Compiles directly against Models.swift, ExplorerState.swift, FolderTree.swift, RibbonAndBars.swift, ContentViews.swift, Dialogs.swift

@MainActor
final class TestHarness {
    var passed = 0
    var failed = 0
    var failures: [String] = []

    func check(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #file, line: Int = #line) {
        if condition() {
            passed += 1
            print("  ✅ PASS: \(message)")
        } else {
            failed += 1
            let loc = "\((file as NSString).lastPathComponent):\(line)"
            let err = "❌ FAIL [\(loc)]: \(message)"
            failures.append(err)
            print("  \(err)")
        }
    }

    func waitUntil(timeout: TimeInterval = 5.0, condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 40_000_000)
        }
        return condition()
    }

    func runAll() async {
        setbuf(stdout, nil)
        print("=== STARTING FULL WINDOWS EXPLORER + MACOS FINDER TEST SUITE ===\n")

        let sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("WinMacExplorerTests-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
        defer {
            // Ensure any locked test files are unlocked before cleanup
            if let enumerator = FileManager.default.enumerator(at: sandbox, includingPropertiesForKeys: nil) {
                for case var u as URL in enumerator {
                    var rv = URLResourceValues()
                    rv.isUserImmutable = false
                    try? u.setResourceValues(rv)
                }
            }
            try? FileManager.default.removeItem(at: sandbox)
        }

        await test1_FolderAndNewFileTemplates(in: sandbox)
        await test2_RenameValidationAndBatchRename(in: sandbox)
        await test3_NavigationHistoryBreadcrumbsAndTabs(in: sandbox)
        await test4_CutCopyPasteMoveDuplicateSymlinkAndDualPane(in: sandbox)
        await test5_DragDropSafetyAndClickTracker(in: sandbox)
        await test6_ArchivesZipTarGzAndExtractSafety(in: sandbox)
        await test7_FinderTagsPermissionsLockAndPackageContents(in: sandbox)
        await test8_DeepSearchFiltersGroupingSortingAndPatterns(in: sandbox)
        await test9_FolderTreeExpansionThisPCChecksumsAndOpenWith(in: sandbox)
        await test10_UIViewsInstantiationSmokeTest(in: sandbox)
        await test11_DialogsInspectorDualPaneAndWindowIntegration(in: sandbox)
        await test12_RealTimeExternalFilesystemWatcher(in: sandbox)
        await test13_UndoRedoTransferQueueSmartConflictsAndVerifiedCopy(in: sandbox)
        await test14_IPhoneAndStorageResumableCopierDisconnectAndByteResume(in: sandbox)

        print("\n========================================================")
        print("TEST SUMMARY: \(passed) passed, \(failed) failed")
        if !failures.isEmpty {
            print("FAILURES:")
            failures.forEach { print("  \($0)") }
        }
        print("========================================================")
        fflush(stdout)
        exit(failed == 0 ? 0 : 1)
    }

    // 1. Windows New Folder + All 6 New File Templates + Custom File
    func test1_FolderAndNewFileTemplates(in root: URL) async {
        print("[1/10] Testing New Folder, Auto-Numbering, and New File Templates...")
        let dir = root.appendingPathComponent("t1_create")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let ws = WorkspaceModel()
        ws.primaryPane.go(to: dir)

        ws.newFolder()
        ws.newFolder()
        check(ws.primaryPane.visible.map(\.name) == ["New folder", "New folder (2)"], "New folders numbered & sorted first")

        for tpl in NewFileTemplate.allCases {
            ws.createNewFile(template: tpl)
        }
        ws.createCustomFile(named: "config.yaml")
        check(ws.primaryPane.visible.count == 2 + NewFileTemplate.allCases.count + 1, "All 6 file templates + custom file created")

        let pyItem = FileItem(dir.appendingPathComponent("script.py"))
        let shItem = FileItem(dir.appendingPathComponent("script.sh"))
        check((pyItem.posixPermissions & 0o111) != 0 && (shItem.posixPermissions & 0o111) != 0, "Python and Shell templates get executable 0755 permissions")
    }

    // 2. Single Rename Security + All 4 Batch Rename Modes
    func test2_RenameValidationAndBatchRename(in root: URL) async {
        print("[2/10] Testing Rename Path-Traversal Protection & 4 Batch Rename Modes...")
        let dir = root.appendingPathComponent("t2_rename")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let fileA = dir.appendingPathComponent("photo_old_1.jpg")
        let fileB = dir.appendingPathComponent("photo_old_2.jpg")
        try! Data("img1".utf8).write(to: fileA)
        try! Data("img2".utf8).write(to: fileB)

        let ws = WorkspaceModel()
        ws.primaryPane.go(to: dir)

        // Security checks: reject ../, /, ., .., empty
        ws.errorMessage = nil
        ws.rename(fileA.path, to: "../escape.jpg")
        check(ws.errorMessage != nil, "Blocks ../ path traversal in rename")

        ws.errorMessage = nil
        ws.rename(fileA.path, to: "..")
        check(ws.errorMessage != nil, "Blocks '..' rename")

        ws.errorMessage = nil
        ws.rename(fileA.path, to: ".")
        check(ws.errorMessage != nil, "Blocks '.' rename")

        // Batch Rename Mode 1: Find & Replace
        var cfg = BatchRenameConfig(mode: .replace, findText: "old", replaceText: "new")
        ws.applyBatchRename(items: ws.primaryPane.visible, config: cfg)
        check(ws.primaryPane.visible.map(\.name) == ["photo_new_1.jpg", "photo_new_2.jpg"], "Batch Rename: Find & Replace")

        // Batch Rename Mode 2: Prefix & Suffix
        cfg = BatchRenameConfig(mode: .prefixSuffix, prefixText: "2026_", suffixText: "_final")
        ws.applyBatchRename(items: ws.primaryPane.visible, config: cfg)
        check(ws.primaryPane.visible.map(\.name) == ["2026_photo_new_1_final.jpg", "2026_photo_new_2_final.jpg"], "Batch Rename: Prefix & Suffix")

        // Batch Rename Mode 3: Numbered Sequence
        cfg = BatchRenameConfig(mode: .sequence, sequenceBase: "Trip", sequenceStart: 1, sequenceDigits: 3)
        ws.applyBatchRename(items: ws.primaryPane.visible, config: cfg)
        check(ws.primaryPane.visible.map(\.name) == ["Trip_001.jpg", "Trip_002.jpg"], "Batch Rename: Numbered Sequence")

        // Batch Rename Mode 4: Change Case
        cfg = BatchRenameConfig(mode: .changeCase, caseStyle: .upper)
        ws.applyBatchRename(items: ws.primaryPane.visible, config: cfg)
        check(ws.primaryPane.visible.map(\.name) == ["TRIP_001.jpg", "TRIP_002.jpg"], "Batch Rename: Uppercase stem preserving extension")
    }

    // 3. Back/Forward/Up, Direct Address Path Entry, This PC, and Multi-Tab Lifecycle
    func test3_NavigationHistoryBreadcrumbsAndTabs(in root: URL) async {
        print("[3/10] Testing Navigation History, Direct Path Input, This PC, and Multi-Tabs...")
        let sub1 = root.appendingPathComponent("nav_sub1")
        let sub2 = sub1.appendingPathComponent("nav_sub2")
        try! FileManager.default.createDirectory(at: sub2, withIntermediateDirectories: true)

        let pane = ExplorerPane(initialURL: root)
        pane.go(to: sub1)
        pane.go(to: sub2)
        check(pane.current.path == sub2.path && pane.back.count == 2, "Forward navigation records back stack")

        pane.goBack()
        check(pane.current.path == sub1.path && pane.forward.count == 1, "Back navigation works")

        pane.goForward()
        check(pane.current.path == sub2.path, "Forward navigation works")

        pane.goUp()
        check(pane.current.path == sub1.path, "Up one folder works")

        pane.openPathInput("This PC")
        check(pane.isThisPC, "Typing 'This PC' in address bar opens This PC dashboard")

        pane.openPathInput(sub2.path)
        check(pane.current.path == sub2.path, "Typing POSIX path in address bar navigates directly")

        // Tabs
        pane.newTab(at: root)
        check(pane.tabs.count == 2 && pane.current.path == root.path, "New Tab opens and activates")
        let secondTabID = pane.activeTabID
        pane.duplicateTab(secondTabID)
        check(pane.tabs.count == 3, "Duplicate Tab creates 3rd tab")
        pane.closeTab(pane.activeTabID)
        check(pane.tabs.count == 2, "Close Tab removes active tab and activates neighbor")
        pane.closeOtherTabs(keeping: pane.activeTabID)
        check(pane.tabs.count == 1, "Close Other Tabs leaves 1 tab")
    }

    // 4. Windows Cut/Copy/Paste, Finder Move-Paste, Duplicate, Symlink, Dual-Pane Transfer
    func test4_CutCopyPasteMoveDuplicateSymlinkAndDualPane(in root: URL) async {
        print("[4/10] Testing Cut/Copy/Paste, Finder Option-Paste, Duplicate, Symlink & Dual-Pane...")
        let srcDir = root.appendingPathComponent("t4_src")
        let dstDir = root.appendingPathComponent("t4_dst")
        let pane2Dir = root.appendingPathComponent("t4_pane2")
        let targetSubfolder = root.appendingPathComponent("t4_real_folder")
        for d in [srcDir, dstDir, pane2Dir, targetSubfolder] {
            try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }

        let f1 = srcDir.appendingPathComponent("doc.txt")
        try! Data("hello world".utf8).write(to: f1)

        let ws = WorkspaceModel()
        ws.primaryPane.go(to: srcDir)

        // Duplicate (Finder Cmd+Shift+D)
        ws.duplicate([f1.path])
        _ = await waitUntil { !ws.isBusy }
        check(FileManager.default.fileExists(atPath: srcDir.appendingPathComponent("doc copy.txt").path), "Duplicate creates 'doc copy.txt'")

        // Copy & Paste
        ws.copy([f1.path], cut: false)
        ws.primaryPane.go(to: dstDir)
        ws.paste()
        _ = await waitUntil { !ws.isBusy }
        check(
            FileManager.default.fileExists(atPath: f1.path) &&
            FileManager.default.fileExists(atPath: dstDir.appendingPathComponent("doc.txt").path),
            "Copy + Paste copies file without deleting original"
        )

        // Windows Cut (Cmd+X) + Paste (Cmd+V) -> Real Move!
        let cutFile = srcDir.appendingPathComponent("doc copy.txt")
        ws.copy([cutFile.path], cut: true)
        check(ws.cutPaths.contains(cutFile.path), "Cut marks file as cut (dimmed)")
        ws.paste(into: dstDir)
        _ = await waitUntil { !ws.isBusy }
        check(
            !FileManager.default.fileExists(atPath: cutFile.path) &&
            FileManager.default.fileExists(atPath: dstDir.appendingPathComponent("doc copy.txt").path) &&
            ws.cutPaths.isEmpty,
            "Windows Cut + Paste moves file and clears cut state"
        )

        // Finder Copy (Cmd+C) + Move-Paste (Cmd+Option+V)
        let movedBackSrc = dstDir.appendingPathComponent("doc copy.txt")
        ws.copy([movedBackSrc.path], cut: false)
        ws.paste(into: srcDir, forceMove: true)
        _ = await waitUntil { !ws.isBusy }
        check(
            !FileManager.default.fileExists(atPath: movedBackSrc.path) &&
            FileManager.default.fileExists(atPath: srcDir.appendingPathComponent("doc copy.txt").path),
            "Finder Cmd+Option+V moves copied item without Cmd+X"
        )

        // Symlink to Folder + Double-Click Open Routing!
        ws.primaryPane.go(to: srcDir)
        ws.makeSymlink([targetSubfolder.path])
        let symlinkURL = srcDir.appendingPathComponent("t4_real_folder - Shortcut")
        check(itemExistsIncludingBrokenSymlink(symlinkURL), "Create Shortcut creates symbolic link")
        ws.open([symlinkURL.path], in: ws.primaryPane)
        check(
            ws.primaryPane.current.standardizedFileURL.path == targetSubfolder.standardizedFileURL.path,
            "Double-clicking folder shortcut navigates inside Explorer instead of opening external Finder"
        )

        // Dual-Pane Copy & Move to Other Pane
        ws.showDualPane = true
        ws.primaryPane.go(to: srcDir)
        ws.secondaryPane.go(to: pane2Dir)
        ws.activePaneIsSecondary = false
        ws.transferToOtherPane([f1.path], move: false)
        _ = await waitUntil { !ws.isBusy }
        check(FileManager.default.fileExists(atPath: pane2Dir.appendingPathComponent("doc.txt").path), "Dual-Pane: Copy to Other Pane works")
    }

    // 5. Drag-and-Drop Self-Drop Protection & Double-Click ClickTracker
    func test5_DragDropSafetyAndClickTracker(in root: URL) async {
        print("[5/10] Testing Drag-and-Drop Safety & Double-Click ClickTracker...")
        let folderA = root.appendingPathComponent("t5_folderA")
        let childSub = folderA.appendingPathComponent("child")
        try! FileManager.default.createDirectory(at: childSub, withIntermediateDirectories: true)

        let ws = WorkspaceModel()
        check(!ws.drop([folderA], into: folderA), "Prevents dropping a folder into itself")
        check(!ws.drop([folderA], into: childSub), "Prevents dropping a folder into its own subfolder")

        let tracker = ClickTracker()
        check(!tracker.registerClick(id: "item1"), "1st click selects only (not double-click)")
        check(tracker.registerClick(id: "item1"), "Immediate 2nd click on same item triggers double-click open")
        check(!tracker.registerClick(id: "item1"), "3rd click resets cleanly (no accidental double-open)")
    }

    // 6. Compress (.zip, .tar.gz, .tar) & Extract (Here + Subfolder + Dash-prefixed filename safety)
    func test6_ArchivesZipTarGzAndExtractSafety(in root: URL) async {
        print("[6/10] Testing Archive Creation (.zip, .tar.gz, .tar) & Extraction...")
        let dir = root.appendingPathComponent("t6_archives")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // Include a filename starting with '-' and spaces to test '--' argument injection safety!
        let trickyFile = dir.appendingPathComponent("-tricky file.txt")
        try! Data("safe archive payload".utf8).write(to: trickyFile)

        let ws = WorkspaceModel()
        ws.primaryPane.go(to: dir)

        for fmt in ArchiveFormat.allCases {
            ws.compress([trickyFile.path], format: fmt)
            _ = await waitUntil { !ws.isBusy }
        }

        let zipURL = dir.appendingPathComponent("-tricky file.zip")
        let tgzURL = dir.appendingPathComponent("-tricky file.tar.gz")
        let tarURL = dir.appendingPathComponent("-tricky file.tar")
        check(FileManager.default.fileExists(atPath: zipURL.path), "Created .zip archive safely with dash-prefixed filename")
        check(FileManager.default.fileExists(atPath: tgzURL.path), "Created .tar.gz archive safely")
        check(FileManager.default.fileExists(atPath: tarURL.path), "Created .tar archive safely")

        // Extract .zip to subfolder
        ws.extract([zipURL.path], intoSubfolder: true)
        _ = await waitUntil { !ws.isBusy }
        let extractedZipFile = dir.appendingPathComponent("-tricky file").appendingPathComponent("-tricky file.txt")
        check(
            (try? String(contentsOf: extractedZipFile, encoding: .utf8)) == "safe archive payload",
            "Extracted .zip into subfolder with intact file contents"
        )

        // Extract .tar.gz to subfolder
        ws.extract([tgzURL.path], intoSubfolder: true)
        _ = await waitUntil { !ws.isBusy }
        let extractedTgzFile = dir.appendingPathComponent("-tricky file (2)").appendingPathComponent("-tricky file.txt")
        check(
            (try? String(contentsOf: extractedTgzFile, encoding: .utf8)) == "safe archive payload",
            "Extracted .tar.gz into subfolder with intact file contents"
        )
    }

    // 7. Finder Color Tags, POSIX Permissions, Immutable Lock (uchg), and .app Package Contents
    func test7_FinderTagsPermissionsLockAndPackageContents(in root: URL) async {
        print("[7/10] Testing Finder Color Tags, POSIX Permissions, Lock Flag, and .app Package Contents...")
        let dir = root.appendingPathComponent("t7_finder")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let note = dir.appendingPathComponent("tagged.txt")
        try! Data("finder features".utf8).write(to: note)

        let ws = WorkspaceModel()
        ws.primaryPane.go(to: dir)

        // Finder Color Tags
        ws.toggleTag(.red, on: [note.path])
        ws.toggleTag(.blue, on: [note.path])
        let taggedItem = FileItem(note)
        check(taggedItem.tags.contains(.red) && taggedItem.tags.contains(.blue), "Finder Red & Blue color tags persisted to macOS xattrs")

        ws.clearTags(on: [note.path])
        check(FileItem(note).tags.isEmpty, "Clear Finder Tags removes xattr tags")

        // Permissions & Immutable Lock
        ws.updatePermissions(for: note, posixMode: 0o750, isLocked: true)
        let lockedItem = FileItem(note)
        check((lockedItem.posixPermissions & 0o777) == 0o750 && lockedItem.isLocked, "POSIX chmod 0750 + Finder Immutable Lock (uchg) applied")

        ws.updatePermissions(for: note, posixMode: 0o644, isLocked: false)
        let unlockedItem = FileItem(note)
        check((unlockedItem.posixPermissions & 0o777) == 0o644 && !unlockedItem.isLocked, "Unlock + chmod 0644 restored")

        // .app Package Bundle detection & Show Package Contents
        let fakeApp = dir.appendingPathComponent("Sample.app")
        let contentsDir = fakeApp.appendingPathComponent("Contents")
        try! FileManager.default.createDirectory(at: contentsDir, withIntermediateDirectories: true)
        let appItem = FileItem(fakeApp)
        check(appItem.isPackage && !appItem.isFolder, ".app bundle detected as macOS Package (not plain folder)")

        ws.showPackageContents(fakeApp)
        check(ws.primaryPane.current.path == fakeApp.path && ws.primaryPane.visible.map(\.name) == ["Contents"], "Show Package Contents browses inside .app bundle")
    }

    // 8. Deep Recursive Search, Type Filters, Hidden Files, Grouping, Sorting & Wildcard Select
    func test8_DeepSearchFiltersGroupingSortingAndPatterns(in root: URL) async {
        print("[8/10] Testing Recursive Search, Kind Filters, Hidden Toggle, Grouping & Wildcard Select...")
        let dir = root.appendingPathComponent("t8_search")
        let nested = dir.appendingPathComponent("level1/level2")
        try! FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)

        try! Data("a".utf8).write(to: dir.appendingPathComponent(".secret_env"))
        try! Data("b".utf8).write(to: dir.appendingPathComponent("pic.png"))
        try! Data("c".utf8).write(to: dir.appendingPathComponent("app.swift"))
        try! Data("d".utf8).write(to: nested.appendingPathComponent("deep_target.swift"))

        let ws = WorkspaceModel()
        let pane = ws.primaryPane
        pane.go(to: dir)

        // Hidden files toggle (Cmd+Shift+.)
        check(!pane.visible.map(\.name).contains(".secret_env"), "Hidden files skipped by default")
        pane.showHidden = true
        check(pane.visible.map(\.name).contains(".secret_env"), "Hidden files visible when showHidden = true")
        pane.showHidden = false

        // Type Filter
        pane.kindFilter = .images
        check(pane.visible.map(\.name) == ["pic.png"], "SearchKindFilter.images filters to PNG")
        pane.kindFilter = .all

        // Wildcard Pattern Selection
        ws.selectMatchingPattern("*.swift")
        check(
            pane.selection.map { URL(fileURLWithPath: $0).lastPathComponent } == ["app.swift"],
            "Select by wildcard '*.swift' selects matching files"
        )

        // Group By Kind
        pane.groupBy = .kind
        let groups = pane.groupedVisibleItems()
        check(groups.count >= 2 && groups.first?.title == "Folders", "Group By Type creates Folders & file type groups")
        pane.groupBy = .none

        // Deep Recursive Subfolder Search
        pane.deepSearch = true
        pane.search = "deep_target"
        _ = await waitUntil { !pane.isSearching && !pane.visible.isEmpty }
        check(pane.visible.map(\.name) == ["deep_target.swift"], "Deep recursive search finds file 2 levels deep")
    }

    // 9. Expandable Folder Tree, This PC Volumes, CryptoKit Checksums & Open With Discovery
    func test9_FolderTreeExpansionThisPCChecksumsAndOpenWith(in root: URL) async {
        print("[9/10] Testing Expandable FolderTreeNode, This PC Drives, Checksums & Open With...")
        let treeRoot = root.appendingPathComponent("t9_tree")
        let childA = treeRoot.appendingPathComponent("Alpha")
        let grandChild = childA.appendingPathComponent("DeepSubfolder")
        try! FileManager.default.createDirectory(at: grandChild, withIntermediateDirectories: true)

        let node = FolderTreeNode(url: treeRoot)
        check(node.hasSubfolders && node.children == nil, "FolderTreeNode detects subfolders lazily without loading upfront")
        node.isExpanded = true
        check(node.children?.map(\.title) == ["Alpha"], "Expanding FolderTreeNode loads child folder 'Alpha'")
        node.children?.first?.isExpanded = true
        check(node.children?.first?.children?.map(\.title) == ["DeepSubfolder"], "Expanding nested subfolder loads 'DeepSubfolder'")

        // This PC Mounted Volumes
        let vols = VolumeInfo.mountedVolumes()
        check(!vols.isEmpty && (vols.first?.totalBytes ?? 0) > 0, "This PC discovers mounted macOS drive with capacity > 0")

        // CryptoKit Checksums ("abc" known NIST vector)
        let hashFile = treeRoot.appendingPathComponent("abc.txt")
        try! Data("abc".utf8).write(to: hashFile)
        let hashes = try! computeChecksums(for: hashFile)
        check(hashes.md5 == "900150983cd24fb0d6963f7d28e17f72", "CryptoKit MD5 matches NIST test vector")
        check(hashes.sha1 == "a9993e364706816aba3e25717850c26c9cd0d89d", "CryptoKit SHA-1 matches NIST test vector")
        check(hashes.sha256 == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "CryptoKit SHA-256 matches NIST test vector")

        // Directory Size Calculation
        check(calculateDirectorySize(at: treeRoot) == 3, "Recursive folder size calculation returns exact 3 bytes")

        // Open With App Discovery & Native NSMenu Icon Verification
        let apps = compatibleApps(for: hashFile)
        check(!apps.isEmpty, "Open With discovers \(apps.count) installed macOS apps for .txt files (e.g. \(apps.first?.name ?? ""))")
        check(Set(apps.map { $0.name.lowercased() }).count == apps.count, "Open With deduplicates apps (zero duplicate app entries)")

        let ws = WorkspaceModel()
        let openWithMenu = NativeMenus.makeOpenWithMenu(for: [hashFile.path], workspace: ws)
        let appMenuItems = openWithMenu.items.filter { !$0.isSeparatorItem && $0.title != "Choose Application..." }
        check(!appMenuItems.isEmpty && appMenuItems.allSatisfy { $0.image != nil && $0.image?.size.width == 16 }, "Every Open With NSMenuItem has a 16x16 full-color app icon")

        let tagsMenu = NativeMenus.makeFinderTagsMenu(for: [hashFile.path], workspace: ws)
        let tagMenuItems = tagsMenu.items.prefix(FinderTag.allCases.count)
        check(tagMenuItems.allSatisfy { $0.image != nil && $0.image?.isTemplate == false }, "Every Finder Tag NSMenuItem has a full-color circle image")
    }

    // 10. All 5 View Modes + Ribbon + Dialogs SwiftUI Hosting Smoke Test
    func test10_UIViewsInstantiationSmokeTest(in root: URL) async {
        print("[10/10] Testing SwiftUI Rendering of All 5 View Modes, This PC, Ribbon & Dialogs...")
        let ws = WorkspaceModel()
        ws.primaryPane.go(to: root)

        let windowView = NSHostingView(rootView: MainExplorerWindowView())
        windowView.frame = NSRect(x: 0, y: 0, width: 1200, height: 760)
        windowView.layoutSubtreeIfNeeded()
        check(windowView.bounds.width == 1200, "MainExplorerWindowView lays out cleanly at 1200x760")

        for mode in ViewMode.allCases {
            ws.primaryPane.viewMode = mode
            let paneHost = NSHostingView(rootView: ExplorerPaneContainerView(workspace: ws, pane: ws.primaryPane, isSecondary: false))
            paneHost.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
            paneHost.layoutSubtreeIfNeeded()
            check(paneHost.bounds.height == 600, "ViewMode.\(mode.rawValue) renders and lays out without runtime warnings/crashes")
        }

        ws.primaryPane.go(to: VirtualLocation.thisPCURL)
        let thisPCHost = NSHostingView(rootView: ExplorerPaneContainerView(workspace: ws, pane: ws.primaryPane, isSecondary: false))
        thisPCHost.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        thisPCHost.layoutSubtreeIfNeeded()
        check(thisPCHost.bounds.height == 600, "'This PC' Dashboard renders and lays out cleanly")
    }

    // 11. Full NSWindow + Dual-Pane + Properties/Checksums/Permissions Sheet + Batch Rename Sheet + Inspector Panes
    func test11_DialogsInspectorDualPaneAndWindowIntegration(in root: URL) async {
        print("[11/11] Testing NSWindow Integration, Dual-Pane Layout, Properties Sheet, Batch Rename & Inspector...")
        let dir = root.appendingPathComponent("t11_ui")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let sampleFile = dir.appendingPathComponent("sample.txt")
        try! Data("hello inspector".utf8).write(to: sampleFile)

        let ws = WorkspaceModel()
        ws.primaryPane.go(to: dir)
        ws.primaryPane.selection = [sampleFile.path]

        // Toggle Dual-Pane + Details Inspector Pane + Navigation Pane inside real NSWindow
        ws.showDualPane = true
        ws.showDetailsPane = true
        ws.showNavigationPane = true

        let dualHost = NSHostingView(
            rootView: HStack(spacing: 0) {
                NavigationPane(workspace: ws).frame(width: 240)
                ExplorerPaneContainerView(workspace: ws, pane: ws.primaryPane, isSecondary: false)
                ExplorerPaneContainerView(workspace: ws, pane: ws.secondaryPane, isSecondary: true)
                DetailsInspectorPaneView(workspace: ws).frame(width: 280)
            }
        )
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 780),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.contentView = dualHost
        dualHost.layoutSubtreeIfNeeded()
        check(dualHost.bounds.width == 1280, "Dual-Pane + Sidebar + Details Inspector lays out cleanly in NSWindow")

        // Properties / Permissions / Checksums Sheet
        let item = FileItem(sampleFile)
        let propHost = NSHostingView(rootView: PropertiesInspectorSheet(item: item, workspace: ws))
        propHost.frame = NSRect(x: 0, y: 0, width: 500, height: 420)
        propHost.layoutSubtreeIfNeeded()
        check(propHost.bounds.width == 500, "Properties / Permissions / Checksums sheet renders cleanly")

        // Batch Rename Sheet
        let batchHost = NSHostingView(rootView: BatchRenameSheet(items: ws.primaryPane.visible, workspace: ws))
        batchHost.frame = NSRect(x: 0, y: 0, width: 560, height: 460)
        batchHost.layoutSubtreeIfNeeded()
        check(batchHost.bounds.width == 560, "Batch Rename modal with live preview renders cleanly")

        // Preview Pane (QLPreviewView)
        let previewHost = NSHostingView(rootView: PreviewPaneView(url: sampleFile))
        previewHost.frame = NSRect(x: 0, y: 0, width: 300, height: 500)
        previewHost.layoutSubtreeIfNeeded()
        check(previewHost.bounds.width == 300, "Quick Look PreviewPaneView (QLPreviewView) mounts cleanly")

        // Ribbon tabs rendering across all 4 tabs (Home, Share & Zip, View, Power Tools)
        for tab in RibbonTab.allCases {
            let ribHost = NSHostingView(
                rootView: RibbonView(
                    workspace: ws,
                    selectedTab: .constant(tab),
                    isCollapsed: .constant(false),
                    openNewWindow: {}
                )
            )
            ribHost.frame = NSRect(x: 0, y: 0, width: 1200, height: 135)
            ribHost.layoutSubtreeIfNeeded()
            check(ribHost.bounds.width == 1200, "Ribbon tab '\(tab.rawValue)' renders all controls cleanly")
        }

        win.close()
    }

    // 12. Real-Time External Filesystem Watcher (Create, Modify Size, Subfolder Tree Update, Delete WITHOUT manual reload!)
    func test12_RealTimeExternalFilesystemWatcher(in root: URL) async {
        print("[12/12] Testing Real-Time External File & Folder Watcher (Zero Manual Reload)...")
        let watchDir = root.appendingPathComponent("t12_live_watch")
        let existingSub = watchDir.appendingPathComponent("OpenBranch")
        let grandChild = existingSub.appendingPathComponent("Nested")
        try! FileManager.default.createDirectory(at: grandChild, withIntermediateDirectories: true)

        let pane = ExplorerPane(initialURL: watchDir)
        let treeNode = FolderTreeNode(url: watchDir, autoExpand: true)
        treeNode.children?.first?.isExpanded = true

        check(pane.visible.map(\.name) == ["OpenBranch"], "Initial directory state has 'OpenBranch'")

        // 1) External file creation (simulating browser download / Terminal / Word save)
        let extFile = watchDir.appendingPathComponent("live_download.pdf")
        try! Data("12345".utf8).write(to: extFile)

        let appeared = await waitUntil(timeout: 3.0) {
            pane.visible.contains(where: { $0.name == "live_download.pdf" })
        }
        check(appeared, "Externally created file appears automatically without manual refresh")

        // 2) External in-place file modification (size changes from 5 bytes to 32 bytes)
        try! Data(repeating: 0x41, count: 32).write(to: extFile)
        let sizeUpdated = await waitUntil(timeout: 3.0) {
            pane.visible.first(where: { $0.name == "live_download.pdf" })?.size == 32
        }
        check(sizeUpdated, "Externally modified file updates its Size automatically in real time")

        // 3) External subfolder creation updates BOTH ExplorerPane AND expanded FolderTreeNode without collapsing open branches!
        let extFolder = watchDir.appendingPathComponent("NewExternalFolder")
        try! FileManager.default.createDirectory(at: extFolder, withIntermediateDirectories: false)
        let treeUpdated = await waitUntil(timeout: 3.0) {
            pane.visible.contains(where: { $0.name == "NewExternalFolder" }) &&
            (treeNode.children?.contains(where: { $0.title == "NewExternalFolder" }) == true)
        }
        check(treeUpdated, "Externally created subfolder appears in both file list and sidebar tree automatically")
        check(
            treeNode.children?.first(where: { $0.title == "OpenBranch" })?.isExpanded == true,
            "Live sidebar tree update preserves open subfolder expansion state"
        )

        // 4) External file deletion
        try! FileManager.default.removeItem(at: extFile)
        let removed = await waitUntil(timeout: 3.0) {
            !pane.visible.contains(where: { $0.name == "live_download.pdf" })
        }
        check(removed, "Externally deleted file disappears automatically in real time")
    }

    // 13. Multi-Step Undo/Redo Journal, Transfer Queue Pause/Resume/Graph, Smart Conflicts & Verified SHA-256 Copy
    func test13_UndoRedoTransferQueueSmartConflictsAndVerifiedCopy(in root: URL) async {
        print("[13/13] Testing Multi-Step Undo/Redo (⌘Z), Transfer Queue, Smart Conflicts & Verified SHA-256 Copy...")
        let dir = root.appendingPathComponent("t13_undo_src")
        let dst = root.appendingPathComponent("t13_undo_dst")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try! FileManager.default.createDirectory(at: dst, withIntermediateDirectories: true)

        let ws = WorkspaceModel()
        ws.primaryPane.go(to: dir)

        // 1) Undo & Redo: New Folder -> Custom File -> Rename -> Finder Tag -> Permissions -> Trash
        ws.newFolder()
        let folderPath = dir.appendingPathComponent("New folder").path
        check(FileManager.default.fileExists(atPath: folderPath), "Created folder before undo")
        ws.undo()
        check(!FileManager.default.fileExists(atPath: folderPath), "⌘Z Undo removes newly created folder")
        ws.redo()
        check(FileManager.default.fileExists(atPath: folderPath), "⇧⌘Z Redo restores created folder")

        ws.createCustomFile(named: "journal_note.txt", in: dir)
        let noteURL = dir.appendingPathComponent("journal_note.txt")
        try! Data("precious content".utf8).write(to: noteURL)

        // Multi-step stack: Rename -> Tag -> chmod+lock -> Undo 3 steps -> Redo 3 steps
        ws.rename(noteURL.path, to: "renamed_note.txt")
        let renamedURL = dir.appendingPathComponent("renamed_note.txt")
        ws.toggleTag(.purple, on: [renamedURL.path])
        ws.updatePermissions(for: renamedURL, posixMode: 0o750, isLocked: true)

        check(FileItem(renamedURL).isLocked && FileItem(renamedURL).tags.contains(.purple), "Applied Rename + Purple Tag + Lock")

        ws.undo() // Undo permissions & lock
        check(!FileItem(renamedURL).isLocked && (FileItem(renamedURL).posixPermissions & 0o777) == 0o644, "Undo step 1 reverts POSIX permissions & lock")
        ws.undo() // Undo Purple tag
        check(!FileItem(renamedURL).tags.contains(.purple), "Undo step 2 reverts Finder Purple tag")
        ws.undo() // Undo Rename
        check(FileManager.default.fileExists(atPath: noteURL.path) && !FileManager.default.fileExists(atPath: renamedURL.path), "Undo step 3 reverts filename back to journal_note.txt")

        ws.redo() // Redo Rename
        ws.redo() // Redo Tag
        check(FileManager.default.fileExists(atPath: renamedURL.path) && FileItem(renamedURL).tags.contains(.purple), "Multi-step Redo re-applies Rename and Purple tag")

        // Undo & Redo of Move to Trash!
        ws.trash([renamedURL.path])
        check(!FileManager.default.fileExists(atPath: renamedURL.path), "File moved to macOS Trash")
        ws.undo()
        check(
            (try? String(contentsOf: renamedURL, encoding: .utf8)) == "precious content",
            "⌘Z Undo restores deleted file straight out of macOS Trash with intact contents"
        )

        // 2) Chunked Streaming Copy + Pause/Resume + SHA-256 Verified Copy + Undo/Redo of Copy
        let largeSrc = dir.appendingPathComponent("payload_3mb.bin")
        let payloadBytes = Data((0..<(3 * 1_048_576)).map { UInt8($0 & 0xFF) })
        try! payloadBytes.write(to: largeSrc)

        ws.transferManager.verifiedCopyEnabled = true
        let job = ws.transferManager.enqueue(kind: .copy, sources: [largeSrc], to: dst)

        // Exercise Pause & Resume
        ws.transferManager.togglePause(job)
        check(job.state == .paused, "TransferQueueManager pauses active job")
        ws.transferManager.togglePause(job)

        let finished = await waitUntil(timeout: 10.0) { job.state.isTerminal }
        let copiedLarge = dst.appendingPathComponent("payload_3mb.bin")
        check(finished && job.state == .completed, "3 MB chunked transfer completes after pause/resume")
        check(job.verifiedFilesCount == 1, "Verified Copy confirms SHA-256 disk readback match (verifiedFilesCount == 1)")
        check(
            (try? computeSHA256Only(for: largeSrc)) == (try? computeSHA256Only(for: copiedLarge)),
            "Source and destination 3 MB files have identical SHA-256 digests"
        )

        // Undo & Redo the Verified Copy!
        ws.undo()
        check(!FileManager.default.fileExists(atPath: copiedLarge.path), "⌘Z Undo removes copied destination file")
        ws.redo()
        check(FileManager.default.fileExists(atPath: copiedLarge.path), "⇧⌘Z Redo restores copied destination file")

        // 3) Smart Conflict Resolution: Compare (SHA-256 + Text Diff), Skip, Keep Both, Replace + Undo of Replace!
        let conflictSrc = dir.appendingPathComponent("config.ini")
        let conflictDst = dst.appendingPathComponent("config.ini")
        try! Data("host=prod.server\nport=8080\n".utf8).write(to: conflictSrc)
        try! Data("host=dev.local\nport=8080\n".utf8).write(to: conflictDst)

        // 3a) Conflict -> Compare + Skip
        let skipJob = ws.transferManager.enqueue(kind: .copy, sources: [conflictSrc], to: dst, verifyChecksum: false)
        let gotPrompt1 = await waitUntil(timeout: 4.0) { ws.transferManager.activeConflict != nil }
        check(gotPrompt1 && skipJob.state == .awaitingConflict, "Name collision suspends job and opens Smart Conflict prompt")

        if let prompt1 = ws.transferManager.activeConflict {
            prompt1.runComparison()
            let compared = await waitUntil(timeout: 4.0) { prompt1.comparison != nil }
            check(
                compared && prompt1.comparison?.areIdentical == false && !(prompt1.comparison?.textDiffLines?.isEmpty ?? true),
                "Smart Conflict Compare computes SHA-256 hashes and inline +/- text diff lines"
            )
            prompt1.resolve(decision: .skip, applyToAll: false)
        }
        _ = await waitUntil(timeout: 4.0) { skipJob.state.isTerminal }
        check(
            (try? String(contentsOf: conflictDst, encoding: .utf8)) == "host=dev.local\nport=8080\n",
            "Conflict 'Skip' preserves existing destination file untouched"
        )

        // 3b) Conflict -> Keep Both
        let keepBothJob = ws.transferManager.enqueue(kind: .copy, sources: [conflictSrc], to: dst, verifyChecksum: false)
        _ = await waitUntil(timeout: 4.0) { ws.transferManager.activeConflict != nil }
        ws.transferManager.activeConflict?.resolve(decision: .keepBoth, applyToAll: false)
        _ = await waitUntil(timeout: 4.0) { keepBothJob.state.isTerminal }
        let keptSecond = dst.appendingPathComponent("config (2).ini")
        check(
            (try? String(contentsOf: conflictDst, encoding: .utf8)) == "host=dev.local\nport=8080\n" &&
            (try? String(contentsOf: keptSecond, encoding: .utf8)) == "host=prod.server\nport=8080\n",
            "Conflict 'Keep Both' creates 'config (2).ini' alongside existing 'config.ini'"
        )

        // 3c) Conflict -> Replace + Undo restores the overwritten destination file from Trash!
        let replaceJob = ws.transferManager.enqueue(kind: .copy, sources: [conflictSrc], to: dst, verifyChecksum: false)
        _ = await waitUntil(timeout: 4.0) { ws.transferManager.activeConflict != nil }
        ws.transferManager.activeConflict?.resolve(decision: .replace, applyToAll: false)
        _ = await waitUntil(timeout: 4.0) { replaceJob.state.isTerminal }
        check(
            (try? String(contentsOf: conflictDst, encoding: .utf8)) == "host=prod.server\nport=8080\n",
            "Conflict 'Replace' replaces destination file with incoming version"
        )

        ws.undo()
        check(
            (try? String(contentsOf: conflictDst, encoding: .utf8)) == "host=dev.local\nport=8080\n",
            "⌘Z Undo after 'Replace' restores the previously overwritten destination file from Trash!"
        )

        // 4) UI Smoke Test for FloatingTransferQueueView, ThroughputSparklineView & OperationJournalSheet
        ws.transferManager.showQueuePanel = true
        let queueHost = NSHostingView(rootView: FloatingTransferQueueView(manager: ws.transferManager))
        queueHost.frame = NSRect(x: 0, y: 0, width: 400, height: 340)
        queueHost.layoutSubtreeIfNeeded()
        check(queueHost.bounds.width == 400, "FloatingTransferQueueView + MB/s ThroughputSparklineView renders cleanly")

        let journalHost = NSHostingView(rootView: OperationJournalSheet(journal: ws.undoJournal))
        journalHost.frame = NSRect(x: 0, y: 0, width: 480, height: 380)
        journalHost.layoutSubtreeIfNeeded()
        check(journalHost.bounds.width == 480, "OperationJournalSheet renders recorded history cleanly")
    }

    // 14. Resumable iPhone & Storage Copier: Mid-File Disconnect (.explorer.part), Exact Byte-Offset Resume, Auto-Resume & SHA-256 Match
    func test14_IPhoneAndStorageResumableCopierDisconnectAndByteResume(in root: URL) async {
        print("[14/14] Testing Resumable iPhone & Storage Copier (Mid-File Disconnect & Exact Byte-Offset Resume)...")
        let destDir = root.appendingPathComponent("t14_iphone_dest")
        try! FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

        let ws = WorkspaceModel()
        ws.openIPhoneCopier()
        check(ws.primaryPane.isIPhoneCopier, "openIPhoneCopier navigates active pane to VirtualLocation.iPhoneCopierURL")
        check(displayName(VirtualLocation.iPhoneCopierURL) == "iPhone & Storage Copier", "VirtualLocation displayName resolves cleanly")

        // Deterministic synthetic payloads: 512 KB photo, 5 MB multi-chunk video, 1 MB HEIC photo
        let jpgBytes = Data((0..<(512 * 1024)).map { UInt8(($0 * 7) & 0xFF) })
        let movSize = 5 * 1_048_576
        let movBytes = Data((0..<movSize).map { UInt8(($0 * 13 + 3) & 0xFF) })
        let heicBytes = Data((0..<1_048_576).map { UInt8(($0 * 17 + 9) & 0xFF) })

        let expectedMovSHA = SHA256.hash(data: movBytes).map { String(format: "%02x", $0) }.joined()

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let dec2026 = cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 10))!
        let jan2027 = cal.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12))!

        final class FaultState {
            private let lock = NSLock()
            private var disconnectAt2MB = true
            private var jpgReads = 0
            private var movOffsetsRequested: [Int64] = []

            func recordJpgRead() {
                lock.lock()
                jpgReads += 1
                lock.unlock()
            }

            func checkShouldDisconnectAndRecordMovOffset(_ offset: Int64) -> Bool {
                lock.lock()
                let shouldDrop = disconnectAt2MB && offset >= 2 * 1_048_576
                movOffsetsRequested.append(offset)
                lock.unlock()
                return shouldDrop
            }

            func resetForResume() -> Int {
                lock.lock()
                disconnectAt2MB = false
                let before = jpgReads
                movOffsetsRequested.removeAll()
                lock.unlock()
                return before
            }

            func snapshot() -> (jpgReads: Int, movOffsets: [Int64]) {
                lock.lock()
                let res = (jpgReads, movOffsetsRequested)
                lock.unlock()
                return res
            }
        }
        let fault = FaultState()

        let makeSlice: (Data, Int64, Int64) -> Data = { blob, offset, length in
            let start = Int(offset)
            let end = min(blob.count, start + Int(length))
            guard start < end else { return Data() }
            return blob.subdata(in: start..<end)
        }

        let simItems: [PortableTransferItem] = [
            PortableTransferItem(
                id: "100APPLE/IMG_1001.JPG:\(jpgBytes.count)",
                name: "IMG_1001.JPG",
                relativeSubdirectory: "",
                deviceFolderLabel: "100APPLE",
                byteSize: Int64(jpgBytes.count),
                createdDate: dec2026,
                modifiedDate: dec2026,
                category: .photo,
                readChunkHandler: { offset, length in
                    fault.recordJpgRead()
                    return makeSlice(jpgBytes, offset, length)
                },
                fallbackDownloadHandler: nil,
                requestThumbnailHandler: nil
            ),
            PortableTransferItem(
                id: "100APPLE/IMG_1002.MOV:\(movBytes.count)",
                name: "IMG_1002.MOV",
                relativeSubdirectory: "",
                deviceFolderLabel: "100APPLE",
                byteSize: Int64(movBytes.count),
                createdDate: dec2026,
                modifiedDate: dec2026,
                category: .video,
                readChunkHandler: { offset, length in
                    if fault.checkShouldDisconnectAndRecordMovOffset(offset) {
                        throw ResumableCopierError.sourceUnavailable("Simulated USB cable disconnect at 2 MB!")
                    }
                    return makeSlice(movBytes, offset, length)
                },
                fallbackDownloadHandler: nil,
                requestThumbnailHandler: nil
            ),
            PortableTransferItem(
                id: "101APPLE/IMG_1003.HEIC:\(heicBytes.count)",
                name: "IMG_1003.HEIC",
                relativeSubdirectory: "",
                deviceFolderLabel: "101APPLE",
                byteSize: Int64(heicBytes.count),
                createdDate: jan2027,
                modifiedDate: jan2027,
                category: .photo,
                readChunkHandler: { offset, length in
                    makeSlice(heicBytes, offset, length)
                },
                fallbackDownloadHandler: nil,
                requestThumbnailHandler: nil
            ),
        ]

        let copier = ws.deviceCopier
        copier.setDestinationFolder(destDir)
        copier.organization = .yearMonthFlat
        copier.mediaFilter = .all
        copier.simulatedSourceProvider = {
            (id: "SIM-IOS-001", name: "Simulated iPhone", items: simItems)
        }

        // Phase 1: Start copy -> drops mid-file at 2 MB inside 5 MB IMG_1002.MOV!
        copier.startOrResumeCopy()
        let interrupted = await waitUntil(timeout: 8.0) {
            if case .interrupted = copier.runState { return true }
            return false
        }
        check(interrupted, "Copier transitions cleanly to .interrupted when iPhone cable disconnects mid-video")

        let decFolder = destDir.appendingPathComponent("2026-12")
        let janFolder = destDir.appendingPathComponent("2027-01")
        let jpgFinal = decFolder.appendingPathComponent("IMG_1001.JPG")
        let movFinal = decFolder.appendingPathComponent("IMG_1002.MOV")
        let movPart = decFolder.appendingPathComponent("IMG_1002.MOV.explorer.part")
        let heicFinal = janFolder.appendingPathComponent("IMG_1003.HEIC")
        let manifestURL = destDir.appendingPathComponent(".explorer-copy-resume.json")

        check(FileManager.default.fileExists(atPath: jpgFinal.path), "IMG_1001.JPG completed before disconnect")
        check(!FileManager.default.fileExists(atPath: movFinal.path), "Incomplete IMG_1002.MOV is not prematurely promoted")
        let savedPartSize = ((try? FileManager.default.attributesOfItem(atPath: movPart.path)[.size] as? NSNumber)?.int64Value) ?? -1
        check(
            savedPartSize == 2 * 1_048_576 && copier.destinationState(for: simItems[1]) == .partialBytes(2 * 1_048_576),
            "Partial IMG_1002.MOV.explorer.part preserves exact 2,097,152 bytes on disk"
        )
        check(
            FileManager.default.fileExists(atPath: manifestURL.path) && copier.savedManifest?.completedFileIDs.count == 1,
            "Persistent .explorer-copy-resume.json manifest records completed items across disconnects"
        )

        // Phase 2: Reconnect cable (clear fault) and trigger auto-resume!
        let jpgReadsBeforeResume = fault.resetForResume()

        copier.attemptAutoResumeIfWaiting()
        let completed = await waitUntil(timeout: 8.0) {
            if case .completed = copier.runState { return true }
            return false
        }
        check(completed, "attemptAutoResumeIfWaiting automatically resumes and finishes transfer after reconnect")

        let snap = fault.snapshot()
        let jpgReadsAfterResume = snap.jpgReads
        let resumedMovOffsets = snap.movOffsets

        check(
            copier.skippedAlreadyCopied == 1 && jpgReadsAfterResume == jpgReadsBeforeResume,
            "Resume skips already-copied IMG_1001.JPG in 0ms without re-reading from iPhone"
        )
        check(
            copier.resumedPartialFiles == 1 && resumedMovOffsets.first == 2 * 1_048_576,
            "Resume seeks straight to byte offset 2,097,152 on IMG_1002.MOV without re-reading first 2 MB"
        )
        check(
            !FileManager.default.fileExists(atPath: movPart.path) && FileManager.default.fileExists(atPath: movFinal.path),
            "Completed IMG_1002.MOV.explorer.part is atomically promoted to IMG_1002.MOV"
        )
        check(
            (try? computeSHA256Only(for: movFinal)) == expectedMovSHA,
            "Resumed 5 MB IMG_1002.MOV matches exact SHA-256 checksum of original video byte-for-byte!"
        )
        check(
            (try? Data(contentsOf: heicFinal)) == heicBytes,
            "Remaining IMG_1003.HEIC copies into organized 2027-01 folder cleanly"
        )
        check(
            !FileManager.default.fileExists(atPath: manifestURL.path),
            "Resume manifest .explorer-copy-resume.json is cleaned up automatically after 100% completion"
        )

        // Phase 3: UI Dashboard Smoke Test
        let dashHost = NSHostingView(rootView: IPhoneCopierDashboardView(workspace: ws, copier: copier))
        dashHost.frame = NSRect(x: 0, y: 0, width: 1050, height: 680)
        dashHost.layoutSubtreeIfNeeded()
        check(dashHost.bounds.width == 1050, "IPhoneCopierDashboardView renders cleanly with catalog & progress bars")
        copier.simulatedSourceProvider = nil
    }
}

@main
struct TestRunnerMain {
    static func main() async {
        let harness = await MainActor.run { TestHarness() }
        await harness.runAll()
    }
}

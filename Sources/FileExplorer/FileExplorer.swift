import AppKit
import SwiftUI

@main
struct FileExplorerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("Windows Style Mac Explorer", id: "explorer") {
            MainExplorerWindowView()
        }
        .defaultSize(width: 1240, height: 780)
        .commands { ExplorerMenuCommands() }
    }
}

extension Notification.Name {
    static let openExternalFolderURLs = Notification.Name("openExternalFolderURLs")
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static var pendingStartupURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImage = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = iconImage
        }
        RightClickEventMonitor.shared.install()
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ sender: NSApplication, open urls: [URL]) {
        Self.pendingStartupURLs.append(contentsOf: urls)
        NotificationCenter.default.post(name: .openExternalFolderURLs, object: urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

// MARK: - Focused Workspace Value for Menu Commands & Shortcuts

struct WorkspaceFocusedKey: FocusedValueKey {
    typealias Value = WorkspaceModel
}

extension FocusedValues {
    var workspace: WorkspaceModel? {
        get { self[WorkspaceFocusedKey.self] }
        set { self[WorkspaceFocusedKey.self] = newValue }
    }
}

// MARK: - Full Menu Bar Commands (Windows Explorer + macOS Finder Shortcuts!)

struct ExplorerMenuCommands: Commands {
    @FocusedValue(\.workspace) private var workspace

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Group {
                Button("New Tab") { workspace?.activePane.newTab() }
                    .keyboardShortcut("t", modifiers: [.command])

                Button("Toggle Dual-Pane Split") { workspace?.showDualPane.toggle() }
                    .keyboardShortcut("d", modifiers: [.command])

                Divider()

                Button("New Folder") { workspace?.newFolder() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])

                Menu("New File") {
                    ForEach(NewFileTemplate.allCases) { tpl in
                        Button(tpl.rawValue) { workspace?.createNewFile(template: tpl) }
                    }
                    Divider()
                    Button("Custom File...") {
                        workspace?.customFileNameText = "untitled.txt"
                        workspace?.showNewCustomFileAlert = true
                    }
                }
                Divider()
            }

            Group {
                Button("Open Selected") { workspace?.openSelected() }
                    .keyboardShortcut(.return, modifiers: [])

                Button("Quick Look") { workspace?.toggleQuickLook() }
                    .keyboardShortcut(.space, modifiers: [])

                Button("Duplicate") {
                    if let ws = workspace { ws.duplicate(ws.activePane.selection) }
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Button("Rename / Batch Rename") { workspace?.startRenameOrBatch() }
                    .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(NSF2FunctionKey)!)), modifiers: [])

                Button("Properties / Get Info") { workspace?.showProperties() }
                    .keyboardShortcut("i", modifiers: [.command])

                Divider()

                Button("Close Tab") {
                    if let pane = workspace?.activePane, pane.tabs.count > 1 {
                        pane.closeTab(pane.activeTabID)
                    } else {
                        NSApp.keyWindow?.performClose(nil)
                    }
                }
                .keyboardShortcut("w", modifiers: [.command])
            }
        }

        CommandGroup(replacing: .undoRedo) {
            Button(workspace?.undoJournal.undoTitle ?? "Undo") {
                if NSApp.keyWindow?.firstResponder is NSTextView {
                    NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                } else {
                    workspace?.undo()
                }
            }
            .keyboardShortcut("z", modifiers: [.command])
            .disabled(!(NSApp.keyWindow?.firstResponder is NSTextView) && !(workspace?.undoJournal.canUndo ?? false))

            Button(workspace?.undoJournal.redoTitle ?? "Redo") {
                if NSApp.keyWindow?.firstResponder is NSTextView {
                    NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
                } else {
                    workspace?.redo()
                }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!(NSApp.keyWindow?.firstResponder is NSTextView) && !(workspace?.undoJournal.canRedo ?? false))

            Button("Operation Journal...") {
                workspace?.showOperationJournal = true
            }
            .keyboardShortcut("y", modifiers: [.command])
        }

        CommandGroup(after: .pasteboard) {
            Button("Move Items Here (Finder Cut-Paste)") {
                workspace?.paste(forceMove: true)
            }
            .keyboardShortcut("v", modifiers: [.command, .option])

            Toggle("Verified Copy (SHA-256 Checksum)", isOn: Binding(
                get: { workspace?.transferManager.verifiedCopyEnabled ?? false },
                set: { workspace?.transferManager.verifiedCopyEnabled = $0 }
            ))

            Button("Show Transfer Queue") {
                workspace?.transferManager.showQueuePanel.toggle()
            }

            Button("Permanent Delete...") {
                if let ws = workspace { ws.confirmPermanentDelete(ws.activePane.selection) }
            }
            .keyboardShortcut(.delete, modifiers: [.command, .option])
        }

        CommandMenu("View") {
            Group {
                Button("Details View") { workspace?.activePane.viewMode = .details }
                    .keyboardShortcut("2", modifiers: [.command])
                Button("Large Icons View") { workspace?.activePane.viewMode = .largeIcons }
                    .keyboardShortcut("1", modifiers: [.command])
                Button("Medium Icons View") { workspace?.activePane.viewMode = .mediumIcons }
                Button("Columns View (Finder)") { workspace?.activePane.viewMode = .columns }
                    .keyboardShortcut("3", modifiers: [.command])
                Button("Tiles View") { workspace?.activePane.viewMode = .tiles }
                    .keyboardShortcut("4", modifiers: [.command])
                Divider()
            }

            Group {
                Button("Toggle Hidden Items") {
                    workspace?.activePane.showHidden.toggle()
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])

                Button("Toggle Navigation Pane") { workspace?.showNavigationPane.toggle() }
                Button("Toggle Preview Pane") { workspace?.showPreviewPane.toggle() }
                Button("Toggle Details Pane") { workspace?.showDetailsPane.toggle() }
                Divider()
                Button("Refresh") { workspace?.reloadAll() }
                    .keyboardShortcut("r", modifiers: [.command])
            }
        }

        CommandMenu("Go") {
            Group {
                Button("Back") { workspace?.activePane.goBack() }
                    .keyboardShortcut("[", modifiers: [.command])
                Button("Forward") { workspace?.activePane.goForward() }
                    .keyboardShortcut("]", modifiers: [.command])
                Button("Enclosing Folder (Up)") { workspace?.activePane.goUp() }
                    .keyboardShortcut(.upArrow, modifiers: [.command])
                Divider()
                Button("This PC") { workspace?.activePane.go(to: VirtualLocation.thisPCURL) }
                Button("iPhone & Storage Copier") { workspace?.openIPhoneCopier() }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                Button("Home") { workspace?.activePane.go(to: FileManager.default.homeDirectoryForCurrentUser) }
            }

            Group {
                Button("Desktop") {
                    workspace?.activePane.go(to: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop"))
                }
                Button("Documents") {
                    workspace?.activePane.go(to: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents"))
                }
                Button("Downloads") {
                    workspace?.activePane.go(to: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads"))
                }
                Button("Applications") {
                    workspace?.activePane.go(to: URL(fileURLWithPath: "/Applications"))
                }
                Divider()
                Button("Go to Folder...") {
                    if let ws = workspace {
                        ws.goToFolderText = ws.activePane.isRealDirectory ? ws.activePane.current.path : "~"
                        ws.showGoToFolderAlert = true
                    }
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])

                Button("Open Terminal Here") { workspace?.openTerminal() }
                    .keyboardShortcut("t", modifiers: [.command, .option])
            }
        }
    }
}

// MARK: - Main Explorer Window View

struct MainExplorerWindowView: View {
    @StateObject private var workspace = WorkspaceModel()
    @State private var ribbonTab: RibbonTab = .home
    @State private var ribbonCollapsed: Bool = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            RibbonView(
                workspace: workspace,
                selectedTab: $ribbonTab,
                isCollapsed: $ribbonCollapsed,
                openNewWindow: { openWindow(id: "explorer") }
            )

            HSplitView {
                if workspace.showNavigationPane {
                    NavigationPane(workspace: workspace)
                        .frame(minWidth: 215, idealWidth: 245, maxWidth: 360)
                }

                if workspace.showDualPane {
                    HSplitView {
                        ExplorerPaneContainerView(
                            workspace: workspace,
                            pane: workspace.primaryPane,
                            isSecondary: false
                        )
                        .frame(minWidth: 340)

                        ExplorerPaneContainerView(
                            workspace: workspace,
                            pane: workspace.secondaryPane,
                            isSecondary: true
                        )
                        .frame(minWidth: 340)
                    }
                    .layoutPriority(1)
                } else {
                    ExplorerPaneContainerView(
                        workspace: workspace,
                        pane: workspace.primaryPane,
                        isSecondary: false
                    )
                    .frame(minWidth: 420)
                    .layoutPriority(1)
                }

                if workspace.showPreviewPane {
                    PreviewPaneView(
                        url: workspace.activePane.selection.count == 1
                            ? workspace.activePane.selection.first.map { URL(fileURLWithPath: $0) }
                            : nil
                    )
                    .frame(minWidth: 230, idealWidth: 300, maxWidth: 420)
                }

                if workspace.showDetailsPane {
                    DetailsInspectorPaneView(workspace: workspace)
                        .frame(minWidth: 230, idealWidth: 280, maxWidth: 380)
                }
            }

            Divider()
            ExplorerStatusBar(workspace: workspace)
        }
        .overlay(alignment: .bottomTrailing) {
            FloatingTransferQueueView(manager: workspace.transferManager)
        }
        .frame(minWidth: 960, minHeight: 540)
        .navigationTitle(displayName(workspace.activePane.current))
        .focusedSceneValue(\.workspace, workspace)
        // Smart Conflict Resolution Sheet (Replace / Skip / Keep Both / Compare)
        .sheet(
            item: Binding<FileConflictPrompt?>(
                get: { workspace.transferManager.activeConflict },
                set: { newVal in
                    if newVal == nil, let existing = workspace.transferManager.activeConflict {
                        existing.resolve(decision: .cancel, applyToAll: true)
                        workspace.transferManager.activeConflict = nil
                    }
                }
            )
        ) { conflict in
            ConflictResolutionSheet(conflict: conflict)
        }
        // Multi-Step Undo / Redo Operation Journal Sheet
        .sheet(isPresented: $workspace.showOperationJournal) {
            OperationJournalSheet(journal: workspace.undoJournal)
        }
        // Properties / Checksums / Permissions Sheet
        .sheet(item: $workspace.propertiesItem) { item in
            PropertiesInspectorSheet(item: item, workspace: workspace)
        }
        // Batch Rename Sheet
        .sheet(
            isPresented: Binding(
                get: { workspace.batchRenameItems != nil },
                set: { if !$0 { workspace.batchRenameItems = nil } }
            )
        ) {
            if let items = workspace.batchRenameItems {
                BatchRenameSheet(items: items, workspace: workspace)
            }
        }
        // Single Item Rename Alert
        .alert(
            "Rename",
            isPresented: Binding(
                get: { workspace.renamingItemID != nil },
                set: { if !$0 { workspace.renamingItemID = nil } }
            ),
            presenting: workspace.renamingItemID
        ) { id in
            TextField("Name", text: $workspace.newNameText)
            Button("Rename") { workspace.rename(id, to: workspace.newNameText) }
            Button("Cancel", role: .cancel) {}
        }
        // Create Custom File Alert
        .alert("Create New File", isPresented: $workspace.showNewCustomFileAlert) {
            TextField("Filename (e.g. notes.txt, config.yaml)", text: $workspace.customFileNameText)
            Button("Create") { workspace.createCustomFile(named: workspace.customFileNameText) }
            Button("Cancel", role: .cancel) {}
        }
        // Go to Folder Alert (Cmd+Shift+G)
        .alert("Go to Folder", isPresented: $workspace.showGoToFolderAlert) {
            TextField("Enter path (e.g. ~/Downloads or /etc)", text: $workspace.goToFolderText)
            Button("Go") { workspace.activePane.openPathInput(workspace.goToFolderText) }
            Button("Cancel", role: .cancel) {}
        }
        // Select by Wildcard Pattern Alert
        .alert("Select by Pattern", isPresented: $workspace.showSelectPatternAlert) {
            TextField("Wildcard pattern (e.g. *.pdf, report*)", text: $workspace.selectPatternText)
            Button("Select") { workspace.selectMatchingPattern(workspace.selectPatternText) }
            Button("Cancel", role: .cancel) {}
        }
        // Permanent Delete Confirmation Dialog
        .alert(
            "Permanently Delete Items?",
            isPresented: Binding(
                get: { workspace.pendingPermanentDeleteIDs != nil },
                set: { if !$0 { workspace.pendingPermanentDeleteIDs = nil } }
            ),
            presenting: workspace.pendingPermanentDeleteIDs
        ) { ids in
            Button("Delete Permanently", role: .destructive) {
                workspace.executePermanentDelete(ids)
            }
            Button("Cancel", role: .cancel) {}
        } message: { ids in
            Text("Are you sure you want to permanently delete \(itemCount(ids.count))? This cannot be undone.")
        }
        // Error Alert
        .alert(
            "File Explorer",
            isPresented: Binding(
                get: { workspace.errorMessage != nil },
                set: { if !$0 { workspace.errorMessage = nil } }
            ),
            presenting: workspace.errorMessage
        ) { _ in
            Button("OK") { workspace.errorMessage = nil }
        } message: { message in
            Text(message)
        }
        .onAppear {
            workspace.deviceCopier.startDeviceBrowser()
            if !AppDelegate.pendingStartupURLs.isEmpty {
                let urls = AppDelegate.pendingStartupURLs
                AppDelegate.pendingStartupURLs.removeAll()
                openExternalURLs(urls)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openExternalFolderURLs)) { note in
            AppDelegate.pendingStartupURLs.removeAll()
            if let urls = note.object as? [URL] {
                openExternalURLs(urls)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            workspace.reloadAll()
        }
    }

    private func openExternalURLs(_ urls: [URL]) {
        for (idx, url) in urls.enumerated() {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
                let folder = isDir.boolValue ? url : url.deletingLastPathComponent()
                if idx == 0 {
                    workspace.activePane.go(to: folder)
                } else {
                    workspace.activePane.newTab(at: folder)
                }
                if !isDir.boolValue {
                    workspace.activePane.selection = [url.path]
                }
            }
        }
    }
}

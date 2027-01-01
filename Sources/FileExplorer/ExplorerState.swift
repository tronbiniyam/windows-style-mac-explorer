import AppKit
import Combine
import Darwin
import Foundation
import Quartz
import SwiftUI

// MARK: - Batch Rename Config

struct BatchRenameConfig {
    enum Mode: String, CaseIterable, Identifiable {
        case replace = "Find & Replace"
        case prefixSuffix = "Add Prefix / Suffix"
        case sequence = "Numbered Sequence"
        case changeCase = "Change Case"

        var id: String { rawValue }
    }

    enum CaseStyle: String, CaseIterable, Identifiable {
        case lower = "lowercase"
        case upper = "UPPERCASE"
        case title = "Title Case"

        var id: String { rawValue }
    }

    var mode: Mode = .replace
    var findText: String = ""
    var replaceText: String = ""
    var prefixText: String = ""
    var suffixText: String = ""
    var sequenceBase: String = "Item"
    var sequenceStart: Int = 1
    var sequenceDigits: Int = 3
    var caseStyle: CaseStyle = .lower

    func previewName(for original: String, index: Int, isFolder: Bool) -> String {
        let ext = isFolder ? "" : (original as NSString).pathExtension
        let stem = isFolder || ext.isEmpty ? original : (original as NSString).deletingPathExtension
        let dotExt = (!isFolder && !ext.isEmpty) ? ".\(ext)" : ""

        switch mode {
        case .replace:
            guard !findText.isEmpty else { return original }
            let newStem = stem.replacingOccurrences(of: findText, with: replaceText)
            return newStem + dotExt
        case .prefixSuffix:
            return "\(prefixText)\(stem)\(suffixText)\(dotExt)"
        case .sequence:
            let num = String(format: "%0\(max(1, sequenceDigits))d", sequenceStart + index)
            let base = sequenceBase.trimmingCharacters(in: .whitespaces).isEmpty ? stem : sequenceBase
            return "\(base)_\(num)\(dotExt)"
        case .changeCase:
            let transformed: String
            switch caseStyle {
            case .lower: transformed = stem.lowercased()
            case .upper: transformed = stem.uppercased()
            case .title: transformed = stem.capitalized
            }
            return transformed + (caseStyle == .lower ? dotExt.lowercased() : dotExt)
        }
    }
}

// MARK: - Native Quick Look Panel Coordinator (Spacebar Popup)

final class QuickLookCoordinator: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookCoordinator()
    var urls: [URL] = []

    func toggle(with urls: [URL]) {
        guard let panel = QLPreviewPanel.shared() else { return }
        if QLPreviewPanel.sharedPreviewPanelExists() && panel.isVisible {
            panel.orderOut(nil)
        } else if !urls.isEmpty {
            self.urls = urls
            panel.dataSource = self
            panel.delegate = self
            panel.reloadData()
            panel.makeKeyAndOrderFront(nil)
        }
    }

    func updateIfVisible(with urls: [URL]) {
        guard QLPreviewPanel.sharedPreviewPanelExists(),
              let panel = QLPreviewPanel.shared(),
              panel.isVisible,
              !urls.isEmpty else { return }
        self.urls = urls
        panel.dataSource = self
        panel.reloadData()
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        urls.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        guard urls.indices.contains(index) else { return nil }
        return urls[index] as NSURL
    }
}

// MARK: - Explorer Tab & Pane State

struct ExplorerTab: Identifiable, Equatable {
    let id: UUID
    var current: URL
    var back: [URL] = []
    var forward: [URL] = []

    init(id: UUID = UUID(), current: URL) {
        self.id = id
        self.current = current
    }

    var title: String {
        displayName(current)
    }
}

final class ExplorerPane: ObservableObject, Identifiable {
    let id = UUID()

    @Published var tabs: [ExplorerTab]
    @Published var activeTabID: UUID

    @Published private(set) var items: [FileItem] = []
    @Published private(set) var visible: [FileItem] = []
    @Published var selection: Set<FileItem.ID> = [] {
        didSet {
            let selectedURLs = selection.sorted().map { URL(fileURLWithPath: $0) }
            QuickLookCoordinator.shared.updateIfVisible(with: selectedURLs)
        }
    }

    @Published var viewMode: ViewMode = .details
    @Published var groupBy: GroupField = .none
    @Published var keepFoldersOnTop: Bool = true {
        didSet { updateVisibleItems() }
    }
    @Published var sortOrder = [KeyPathComparator(\FileItem.name, comparator: String.StandardComparator.localizedStandard)] {
        didSet { updateVisibleItems() }
    }
    @Published var search: String = "" {
        didSet {
            if deepSearch {
                triggerDeepSearch()
            } else {
                updateVisibleItems()
            }
        }
    }
    @Published var deepSearch: Bool = false {
        didSet {
            if deepSearch && !search.isEmpty {
                triggerDeepSearch()
            } else {
                reload()
            }
        }
    }
    @Published var kindFilter: SearchKindFilter = .all {
        didSet { updateVisibleItems() }
    }
    @Published var showHidden: Bool = false {
        didSet { reload() }
    }
    @Published var showExtensions: Bool = true
    @Published var showCheckboxes: Bool = false
    @Published private(set) var isSearching: Bool = false

    private var searchTask: Task<Void, Never>?
    private var directoryWatcher: DirectoryWatcher?
    private var watchedPath: String?
    private var watchedSubtree: Bool = false
    var onError: ((String) -> Void)?
    var onDirectoryStructureChanged: (() -> Void)?

    init(initialURL: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let firstTab = ExplorerTab(current: initialURL)
        self.tabs = [firstTab]
        self.activeTabID = firstTab.id
        reload()
    }

    deinit {
        directoryWatcher?.stop()
    }

    var activeTabIndex: Int {
        tabs.firstIndex(where: { $0.id == activeTabID }) ?? 0
    }

    var current: URL {
        get { tabs[activeTabIndex].current }
        set {
            tabs[activeTabIndex].current = newValue
            search = ""
            reload()
        }
    }

    var back: [URL] { tabs[activeTabIndex].back }
    var forward: [URL] { tabs[activeTabIndex].forward }
    var isThisPC: Bool { VirtualLocation.isThisPC(current) }
    var isIPhoneCopier: Bool { VirtualLocation.isIPhoneCopier(current) }
    var activeTagFilter: FinderTag? { VirtualLocation.parseTag(current) }
    var isRealDirectory: Bool { !VirtualLocation.isVirtual(current) }

    // MARK: Tab Management

    func newTab(at url: URL? = nil) {
        let target = url ?? (isRealDirectory ? current : FileManager.default.homeDirectoryForCurrentUser)
        let tab = ExplorerTab(current: target)
        tabs.append(tab)
        activeTabID = tab.id
        selection = []
        search = ""
        reload()
    }

    func duplicateTab(_ id: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        var copy = tabs[idx]
        let newTab = ExplorerTab(current: copy.current)
        copy.back = tabs[idx].back
        tabs.insert(newTab, at: idx + 1)
        activeTabID = newTab.id
        selection = []
        reload()
    }

    func closeTab(_ id: UUID) {
        guard tabs.count > 1, let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        let wasActive = (activeTabID == id)
        tabs.remove(at: idx)
        if wasActive {
            let nextIdx = min(idx, tabs.count - 1)
            activeTabID = tabs[nextIdx].id
            selection = []
            search = ""
            reload()
        }
    }

    func closeOtherTabs(keeping id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        tabs = [tab]
        activeTabID = tab.id
        reload()
    }

    func selectTab(_ id: UUID) {
        guard activeTabID != id, tabs.contains(where: { $0.id == id }) else { return }
        activeTabID = id
        selection = []
        search = ""
        reload()
    }

    // MARK: Navigation

    func go(to url: URL, inNewTab: Bool = false) {
        if inNewTab {
            newTab(at: url)
            return
        }
        guard url.path != current.path else { return }
        let idx = activeTabIndex
        tabs[idx].back.append(tabs[idx].current)
        tabs[idx].forward.removeAll()
        tabs[idx].current = url
        selection = []
        searchTask?.cancel()
        if !search.isEmpty { search = "" }
        reload()
    }

    func goBack() {
        let idx = activeTabIndex
        guard let prev = tabs[idx].back.popLast() else { return }
        tabs[idx].forward.append(tabs[idx].current)
        tabs[idx].current = prev
        selection = []
        reload()
    }

    func goForward() {
        let idx = activeTabIndex
        guard let next = tabs[idx].forward.popLast() else { return }
        tabs[idx].back.append(tabs[idx].current)
        tabs[idx].current = next
        selection = []
        reload()
    }

    func goUp() {
        if VirtualLocation.isVirtual(current) { return }
        if current.path == "/" {
            go(to: VirtualLocation.thisPCURL)
        } else {
            go(to: current.deletingLastPathComponent())
        }
    }

    func openPathInput(_ rawPath: String) {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.caseInsensitiveCompare("This PC") == .orderedSame {
            go(to: VirtualLocation.thisPCURL)
            return
        }
        let lower = trimmed.lowercased()
        if lower == "iphone" || lower == "iphone copier" || lower == "iphone & storage copier" {
            go(to: VirtualLocation.iPhoneCopierURL)
            return
        }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
            onError?("Can't find \"\(trimmed)\". Check the spelling and try again.")
            return
        }
        if isDir.boolValue {
            go(to: url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Loading & Deep Search

    func reload(silent: Bool = false) {
        searchTask?.cancel()
        isSearching = false

        if isThisPC || isIPhoneCopier {
            stopDirectoryWatcher()
            items = []
            visible = []
            selection = []
            return
        }

        if let tag = activeTagFilter {
            stopDirectoryWatcher()
            loadTaggedFiles(tag: tag)
            return
        }

        ensureDirectoryWatcher()

        if deepSearch && !search.isEmpty {
            triggerDeepSearch()
            return
        }

        // If the watched directory was deleted externally, step up to the nearest existing ancestor
        if !FileManager.default.fileExists(atPath: current.path) {
            stepUpToExistingAncestor()
            return
        }

        do {
            let loaded = try FileManager.default
                .contentsOfDirectory(
                    at: current,
                    includingPropertiesForKeys: Array(FileItem.resourceKeys),
                    options: showHidden ? [] : .skipsHiddenFiles
                )
                .map(FileItem.init)

            if silent && loaded == items {
                return
            }

            let oldFolderSet = Set(items.filter(\.isFolder).map(\.id))
            let newFolderSet = Set(loaded.filter(\.isFolder).map(\.id))

            items = loaded
            updateVisibleItems()
            selection.formIntersection(items.map(\.id))

            if silent && oldFolderSet != newFolderSet {
                onDirectoryStructureChanged?()
            }
        } catch {
            if !silent {
                items = []
                visible = []
                onError?(error.localizedDescription)
                selection = []
            }
        }
    }

    private func stopDirectoryWatcher() {
        directoryWatcher?.stop()
        directoryWatcher = nil
        watchedPath = nil
        watchedSubtree = false
    }

    private func ensureDirectoryWatcher() {
        guard isRealDirectory else {
            stopDirectoryWatcher()
            return
        }
        let stdPath = current.standardizedFileURL.path
        let needSubtree = deepSearch
        if watchedPath == stdPath && watchedSubtree == needSubtree && directoryWatcher != nil {
            return
        }
        directoryWatcher?.stop()
        watchedPath = stdPath
        watchedSubtree = needSubtree
        directoryWatcher = DirectoryWatcher(
            url: current,
            watchSubtree: needSubtree,
            debounceInterval: 0.12,
            onRootDeleted: { [weak self] in
                self?.stepUpToExistingAncestor()
            },
            onChange: { [weak self] in
                self?.reload(silent: true)
            }
        )
    }

    private func stepUpToExistingAncestor() {
        var ancestor = current.deletingLastPathComponent()
        while ancestor.path != "/" && !FileManager.default.fileExists(atPath: ancestor.path) {
            ancestor = ancestor.deletingLastPathComponent()
        }
        tabs[activeTabIndex].current = ancestor
        selection = []
        onDirectoryStructureChanged?()
        reload(silent: true)
    }

    private func loadTaggedFiles(tag: FinderTag) {
        isSearching = true
        let root = FileManager.default.homeDirectoryForCurrentUser
        let includeHidden = showHidden
        searchTask = Task.detached(priority: .userInitiated) { [weak self] in
            var results: [FileItem] = []
            let opts: FileManager.DirectoryEnumerationOptions = includeHidden
                ? [.skipsPackageDescendants]
                : [.skipsHiddenFiles, .skipsPackageDescendants]
            if let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.tagNamesKey, .isDirectoryKey, .isPackageKey],
                options: opts
            ) {
                for case let url as URL in enumerator {
                    if Task.isCancelled { return }
                    if url.path.contains("/Library/") {
                        enumerator.skipDescendants()
                        continue
                    }
                    if let vals = try? url.resourceValues(forKeys: [.tagNamesKey]),
                       let names = vals.tagNames,
                       names.compactMap(FinderTag.from).contains(tag) {
                        results.append(FileItem(url))
                        if results.count >= 500 { break }
                    }
                }
            }
            let finalResults = results
            await MainActor.run { [weak self] in
                guard let self, !Task.isCancelled else { return }
                self.items = finalResults
                self.isSearching = false
                self.updateVisibleItems()
            }
        }
    }

    private func triggerDeepSearch() {
        searchTask?.cancel()
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, isRealDirectory else {
            isSearching = false
            reload()
            return
        }

        isSearching = true
        let root = current
        let includeHidden = showHidden
        searchTask = Task.detached(priority: .userInitiated) { [weak self] in
            var found: [FileItem] = []
            let opts: FileManager.DirectoryEnumerationOptions = includeHidden
                ? [.skipsPackageDescendants]
                : [.skipsHiddenFiles, .skipsPackageDescendants]
            if let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: Array(FileItem.resourceKeys),
                options: opts
            ) {
                for case let url as URL in enumerator {
                    if Task.isCancelled { return }
                    if url.lastPathComponent.localizedCaseInsensitiveContains(query) {
                        found.append(FileItem(url))
                        if found.count >= 1000 { break }
                    }
                }
            }
            let finalFound = found
            await MainActor.run { [weak self] in
                guard let self, !Task.isCancelled else { return }
                self.items = finalFound
                self.isSearching = false
                self.updateVisibleItems()
            }
        }
    }

    func updateVisibleItems() {
        let queryFiltered: [FileItem]
        if search.isEmpty || deepSearch {
            queryFiltered = items
        } else {
            queryFiltered = items.filter { $0.name.localizedCaseInsensitiveContains(search) }
        }
        let kindFiltered = queryFiltered.filter { kindFilter.matches($0) }
        let sorted = kindFiltered.sorted(using: sortOrder)
        if keepFoldersOnTop {
            visible = sorted.filter(\.isFolder) + sorted.filter { !$0.isFolder }
        } else {
            visible = sorted
        }
    }

    // MARK: Grouping Support

    func groupedVisibleItems() -> [(title: String, items: [FileItem])] {
        guard groupBy != .none else { return [("", visible)] }
        var buckets: [String: [FileItem]] = [:]
        var order: [String] = []

        for item in visible {
            let key: String
            switch groupBy {
            case .none:
                key = ""
            case .kind:
                key = item.isFolder ? "Folders" : (item.kind.isEmpty ? "Other" : item.kind)
            case .dateModified:
                let cal = Calendar.current
                if cal.isDateInToday(item.modified) {
                    key = "Today"
                } else if cal.isDateInYesterday(item.modified) {
                    key = "Yesterday"
                } else if let weekAgo = cal.date(byAdding: .day, value: -7, to: Date()), item.modified >= weekAgo {
                    key = "Earlier this week"
                } else if let monthAgo = cal.date(byAdding: .day, value: -30, to: Date()), item.modified >= monthAgo {
                    key = "Earlier this month"
                } else {
                    key = "A long time ago"
                }
            case .size:
                if item.isFolder {
                    key = "Folders"
                } else if item.size == 0 {
                    key = "Empty (0 KB)"
                } else if item.size < 100 * 1024 {
                    key = "Tiny (0 - 100 KB)"
                } else if item.size < 5 * 1024 * 1024 {
                    key = "Medium (100 KB - 5 MB)"
                } else if item.size < 100 * 1024 * 1024 {
                    key = "Large (5 MB - 100 MB)"
                } else {
                    key = "Huge (> 100 MB)"
                }
            case .tag:
                key = item.tags.first?.rawValue ?? "Untagged"
            }

            if buckets[key] == nil {
                order.append(key)
                buckets[key] = []
            }
            buckets[key]?.append(item)
        }

        return order.map { ($0, buckets[$0] ?? []) }
    }
}

// MARK: - Reliable Zero-Delay Double-Click Tracker

final class ClickTracker {
    private var lastID: String?
    private var lastTime: TimeInterval = 0

    func registerClick(id: String) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        let threshold = max(0.25, NSEvent.doubleClickInterval)
        if lastID == id && (now - lastTime) <= threshold {
            lastID = nil
            lastTime = 0
            return true
        }
        lastID = id
        lastTime = now
        return false
    }
}

// MARK: - Workspace Model (Owns Panes, Clipboard, Power Tools, Dialogs)

final class WorkspaceModel: ObservableObject {
    let clickTracker = ClickTracker()
    let undoJournal = UndoRedoJournal()
    let transferManager = TransferQueueManager()
    let deviceCopier = ResumableDeviceCopierManager()
    private static let defaultPins = ["Desktop", "Downloads", "Documents", "Pictures", "Movies", "Music"]
        .map { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent($0).path }

    @Published var primaryPane: ExplorerPane
    @Published var secondaryPane: ExplorerPane
    @Published var activePaneIsSecondary: Bool = false

    @Published var showDualPane: Bool = false {
        didSet {
            if !showDualPane { activePaneIsSecondary = false }
        }
    }
    @Published var showNavigationPane: Bool = true
    @Published var showPreviewPane: Bool = false
    @Published var showDetailsPane: Bool = false

    @Published var pinned: [String] = UserDefaults.standard.stringArray(forKey: "pinned") ?? WorkspaceModel.defaultPins {
        didSet { UserDefaults.standard.set(pinned, forKey: "pinned") }
    }
    @Published private(set) var cutPaths: Set<String> = []
    @Published var treeRefreshToken = UUID()

    // Background Operations Status
    @Published var isBusy: Bool = false
    @Published var operationStatus: String?
    @Published var errorMessage: String?

    // Dialog States
    @Published var propertiesItem: FileItem?
    @Published var batchRenameItems: [FileItem]?
    @Published var renamingItemID: String?
    @Published var newNameText: String = ""
    @Published var showNewCustomFileAlert: Bool = false
    @Published var customFileNameText: String = "untitled.txt"
    @Published var showGoToFolderAlert: Bool = false
    @Published var goToFolderText: String = ""
    @Published var showSelectPatternAlert: Bool = false
    @Published var selectPatternText: String = "*.*"
    @Published var pendingPermanentDeleteIDs: Set<String>?
    @Published var showOperationJournal: Bool = false

    private var cancellables: Set<AnyCancellable> = []

    init() {
        let p1 = ExplorerPane(initialURL: FileManager.default.homeDirectoryForCurrentUser)
        let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        let p2 = ExplorerPane(initialURL: FileManager.default.fileExists(atPath: downloads.path) ? downloads : FileManager.default.homeDirectoryForCurrentUser)
        self.primaryPane = p1
        self.secondaryPane = p2

        p1.onError = { [weak self] msg in self?.errorMessage = msg }
        p2.onError = { [weak self] msg in self?.errorMessage = msg }

        p1.onDirectoryStructureChanged = { [weak self] in self?.treeRefreshToken = UUID() }
        p2.onDirectoryStructureChanged = { [weak self] in self?.treeRefreshToken = UUID() }

        p1.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        p2.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        undoJournal.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        transferManager.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        deviceCopier.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)

        undoJournal.onAfterUndoOrRedo = { [weak self] in
            self?.reloadAll()
        }
        undoJournal.onError = { [weak self] msg in
            self?.errorMessage = msg
        }

        transferManager.undoJournal = undoJournal
        transferManager.onError = { [weak self] msg in
            self?.errorMessage = msg
        }
        transferManager.onQueueStateChanged = { [weak self] busy, status in
            guard let self else { return }
            self.isBusy = busy
            self.operationStatus = status
        }
        transferManager.onTransferFinishedSelectInFolder = { [weak self] folder, createdPaths in
            guard let self else { return }
            self.reloadAll()
            if self.activePane.current.standardizedFileURL.path == folder.standardizedFileURL.path && !createdPaths.isEmpty {
                self.activePane.selection = createdPaths
            }
        }

        // Watch external USB / DMG / Network volume mounts, unmounts, and renames in real time
        let wsNC = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification,
        ] {
            wsNC.publisher(for: name)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    self?.reloadAll()
                }
                .store(in: &cancellables)
        }
    }

    var activePane: ExplorerPane {
        (showDualPane && activePaneIsSecondary) ? secondaryPane : primaryPane
    }

    var inactivePane: ExplorerPane {
        (showDualPane && activePaneIsSecondary) ? primaryPane : secondaryPane
    }

    func reloadAll() {
        primaryPane.reload()
        if showDualPane { secondaryPane.reload() }
        treeRefreshToken = UUID()
    }

    func openIPhoneCopier(selectingDeviceID: String? = nil) {
        if deviceCopier.simulatedSourceProvider == nil {
            deviceCopier.startDeviceBrowser()
        }
        if let devID = selectingDeviceID {
            deviceCopier.selectedDeviceID = devID
            deviceCopier.selectedSourceModeIsFolder = false
        }
        activePane.go(to: VirtualLocation.iPhoneCopierURL)
    }

    func undo() {
        undoJournal.undo()
    }

    func redo() {
        undoJournal.redo()
    }

    private static func performCaseSafeMove(from source: URL, to target: URL) throws {
        if source.deletingLastPathComponent().standardizedFileURL.path == target.deletingLastPathComponent().standardizedFileURL.path,
           source.lastPathComponent.caseInsensitiveCompare(target.lastPathComponent) == .orderedSame {
            let tempURL = source.deletingLastPathComponent().appendingPathComponent(".undo-case-\(UUID().uuidString)")
            try FileManager.default.moveItem(at: source, to: tempURL)
            try FileManager.default.moveItem(at: tempURL, to: target)
        } else {
            try FileManager.default.moveItem(at: source, to: target)
        }
    }

    private func recordCreatedItemsUndo(urls: [URL], title: String, icon: String) {
        guard !urls.isEmpty else { return }
        var trashedPairs: [(original: URL, trashed: URL)] = []
        undoJournal.record(
            title: title,
            icon: icon,
            undo: {
                trashedPairs.removeAll()
                for u in urls where itemExistsIncludingBrokenSymlink(u) {
                    var res: NSURL?
                    try FileManager.default.trashItem(at: u, resultingItemURL: &res)
                    if let t = res as URL? {
                        trashedPairs.append((u, t))
                    }
                }
                return "Undid \(title)"
            },
            redo: {
                for pair in trashedPairs where itemExistsIncludingBrokenSymlink(pair.trashed) {
                    try FileManager.default.moveItem(at: pair.trashed, to: pair.original)
                }
                return "Redid \(title)"
            }
        )
    }

    // MARK: Open, Quick Look, Reveal, Package Contents

    func open(_ ids: Set<FileItem.ID>, in pane: ExplorerPane? = nil, inNewTab: Bool = false) {
        let targetPane = pane ?? activePane
        guard !ids.isEmpty else { return }

        let urls = ids.sorted().map { URL(fileURLWithPath: $0) }
        if urls.count == 1, let first = urls.first {
            let resolved = first.resolvingSymlinksInPath()
            let vals = try? resolved.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if vals?.isDirectory == true && vals?.isPackage != true {
                targetPane.go(to: resolved, inNewTab: inNewTab)
                return
            }
            NSWorkspace.shared.open(first)
            return
        }

        for url in urls {
            let resolved = url.resolvingSymlinksInPath()
            let vals = try? resolved.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if vals?.isDirectory == true && vals?.isPackage != true {
                targetPane.newTab(at: resolved)
            } else {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func openSelected() {
        guard !activePane.selection.isEmpty else { return }
        open(activePane.selection, in: activePane)
    }

    func openWith(_ ids: Set<FileItem.ID>, appURL: URL) {
        let urls = ids.sorted().map { URL(fileURLWithPath: $0) }
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
    }

    func chooseAppAndOpen(_ ids: Set<FileItem.ID>) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.application]
        panel.prompt = "Open With"
        if panel.runModal() == .OK, let appURL = panel.url {
            openWith(ids, appURL: appURL)
        }
    }

    func showPackageContents(_ url: URL) {
        activePane.go(to: url)
    }

    func toggleQuickLook() {
        let urls = activePane.selection.sorted().map { URL(fileURLWithPath: $0) }
        QuickLookCoordinator.shared.toggle(with: urls)
    }

    func revealInFinder(_ ids: Set<FileItem.ID>) {
        let urls = ids.isEmpty
            ? (activePane.isRealDirectory ? [activePane.current] : [])
            : ids.sorted().map { URL(fileURLWithPath: $0) }
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func openTerminal(at folder: URL? = nil) {
        let target = folder ?? (activePane.isRealDirectory ? activePane.current : FileManager.default.homeDirectoryForCurrentUser)
        NSWorkspace.shared.open(
            [target],
            withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
            configuration: NSWorkspace.OpenConfiguration()
        )
    }

    func openInEditor(at url: URL? = nil) {
        let target = url ?? (activePane.selection.first.map { URL(fileURLWithPath: $0) } ?? activePane.current)
        let editorCandidates = [
            "/Applications/Visual Studio Code.app",
            "/Applications/Cursor.app",
            "/Applications/Sublime Text.app",
            "/System/Applications/TextEdit.app",
        ]
        if let found = editorCandidates.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            NSWorkspace.shared.open([target], withApplicationAt: URL(fileURLWithPath: found), configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(target)
        }
    }

    func ejectVolume(_ url: URL) {
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: url)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Pinning & Properties

    func pin(_ ids: Set<FileItem.ID>) {
        let folders: [String]
        if ids.isEmpty {
            folders = activePane.isRealDirectory ? [activePane.current.path] : []
        } else {
            folders = ids.filter { path in
                var isDir: ObjCBool = false
                return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
            }
        }
        for path in folders where !pinned.contains(path) {
            pinned.append(path)
        }
    }

    func unpin(_ path: String) {
        pinned.removeAll { $0 == path }
    }

    func showProperties(_ ids: Set<FileItem.ID>? = nil) {
        let targetIDs = ids ?? activePane.selection
        if let first = targetIDs.first {
            propertiesItem = activePane.items.first(where: { $0.id == first }) ?? FileItem(URL(fileURLWithPath: first))
        } else if activePane.isRealDirectory {
            propertiesItem = FileItem(activePane.current)
        }
    }

    // MARK: Create Folder & New Files

    func newFolder(in targetDir: URL? = nil) {
        let folder = targetDir ?? activePane.current
        guard !VirtualLocation.isVirtual(folder) else { return }
        let url = uniqueURL("New folder", in: folder)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            recordCreatedItemsUndo(urls: [url], title: "New Folder", icon: "folder.badge.plus")
            reloadAll()
            if folder.path == activePane.current.path {
                activePane.selection = [url.path]
                startRename(url.path)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createNewFile(template: NewFileTemplate, in targetDir: URL? = nil) {
        let folder = targetDir ?? activePane.current
        guard !VirtualLocation.isVirtual(folder) else { return }
        let url = uniqueURL(template.defaultFilename, in: folder)
        do {
            try Data(template.initialContent.utf8).write(to: url)
            if template == .shell || template == .python {
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            }
            recordCreatedItemsUndo(urls: [url], title: "New File \"\(url.lastPathComponent)\"", icon: "doc.badge.plus")
            reloadAll()
            activePane.selection = [url.path]
            startRename(url.path)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createCustomFile(named rawName: String, in targetDir: URL? = nil) {
        let folder = targetDir ?? activePane.current
        guard !VirtualLocation.isVirtual(folder) else { return }
        guard isValidSingleFilename(rawName) else {
            errorMessage = "Invalid file name \"\(rawName)\"."
            return
        }
        let url = uniqueURL(rawName, in: folder)
        do {
            try Data().write(to: url)
            recordCreatedItemsUndo(urls: [url], title: "New File \"\(url.lastPathComponent)\"", icon: "doc.badge.plus")
            reloadAll()
            activePane.selection = [url.path]
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Rename & Batch Rename

    func startRename(_ id: String) {
        renamingItemID = id
        newNameText = URL(fileURLWithPath: id).lastPathComponent
    }

    func startRenameOrBatch() {
        let sel = activePane.selection
        if sel.count == 1, let first = sel.first {
            startRename(first)
        } else if sel.count > 1 {
            let selectedItems = activePane.visible.filter { sel.contains($0.id) }
            if !selectedItems.isEmpty {
                batchRenameItems = selectedItems
            }
        }
    }

    func rename(_ id: String, to newName: String) {
        let source = URL(fileURLWithPath: id)
        let oldName = source.lastPathComponent
        guard newName != oldName else { return }
        guard isValidSingleFilename(newName) else {
            errorMessage = "A name can't be empty, \".\", \"..\", or contain \"/\"."
            return
        }
        let dir = source.deletingLastPathComponent()
        let target = dir.appendingPathComponent(newName)
        do {
            try Self.performCaseSafeMove(from: source, to: target)
            undoJournal.record(
                title: "Rename \"\(oldName)\" → \"\(newName)\"",
                icon: "pencil",
                undo: {
                    try Self.performCaseSafeMove(from: target, to: source)
                    return "Renamed back to \"\(oldName)\""
                },
                redo: {
                    try Self.performCaseSafeMove(from: source, to: target)
                    return "Renamed to \"\(newName)\""
                }
            )
            reloadAll()
            activePane.selection = [target.path]
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func applyBatchRename(items: [FileItem], config: BatchRenameConfig) {
        var newSelection: Set<String> = []
        var renamedPairs: [(oldURL: URL, newURL: URL)] = []

        for (idx, item) in items.enumerated() {
            let proposed = config.previewName(for: item.name, index: idx, isFolder: item.isFolder)
            guard proposed != item.name, isValidSingleFilename(proposed) else {
                newSelection.insert(item.id)
                continue
            }
            let dir = item.url.deletingLastPathComponent()
            do {
                let finalDest: URL
                if item.name.caseInsensitiveCompare(proposed) == .orderedSame {
                    finalDest = dir.appendingPathComponent(proposed)
                    try Self.performCaseSafeMove(from: item.url, to: finalDest)
                } else {
                    finalDest = uniqueURL(proposed, in: dir)
                    try FileManager.default.moveItem(at: item.url, to: finalDest)
                }
                renamedPairs.append((item.url, finalDest))
                newSelection.insert(finalDest.path)
            } catch {
                errorMessage = error.localizedDescription
                break
            }
        }

        if !renamedPairs.isEmpty {
            let pairs = renamedPairs
            undoJournal.record(
                title: "Batch Rename \(itemCount(pairs.count))",
                icon: "character.cursor.ibeam",
                undo: {
                    for pair in pairs.reversed() {
                        try Self.performCaseSafeMove(from: pair.newURL, to: pair.oldURL)
                    }
                    return "Undid Batch Rename (\(itemCount(pairs.count)))"
                },
                redo: {
                    for pair in pairs {
                        try Self.performCaseSafeMove(from: pair.oldURL, to: pair.newURL)
                    }
                    return "Redid Batch Rename (\(itemCount(pairs.count)))"
                }
            )
        }

        reloadAll()
        activePane.selection = newSelection
    }

    // MARK: Clipboard, Duplicate, Symlink, Dual-Pane Transfer

    func copy(_ ids: Set<FileItem.ID>, cut: Bool) {
        guard !ids.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(ids.sorted().map { URL(fileURLWithPath: $0) as NSURL })
        cutPaths = cut ? ids : []
    }

    func copyPaths(_ ids: Set<FileItem.ID>, shellEscaped: Bool = false) {
        let paths = ids.isEmpty ? [activePane.current.path] : ids.sorted()
        let formatted = shellEscaped ? paths.map(shellEscapedPath) : paths
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(formatted.joined(separator: shellEscaped ? " " : "\n"), forType: .string)
    }

    func copyFilenames(_ ids: Set<FileItem.ID>) {
        guard !ids.isEmpty else { return }
        let names = ids.sorted().map { URL(fileURLWithPath: $0).lastPathComponent }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(names.joined(separator: "\n"), forType: .string)
    }

    func paste(into targetFolder: URL? = nil, forceMove: Bool = false) {
        let dest = targetFolder ?? activePane.current
        guard !VirtualLocation.isVirtual(dest) else { return }
        let sources = NSPasteboard.general.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
        guard !sources.isEmpty else { return }
        let shouldMove = forceMove || (!cutPaths.isEmpty && Set(sources.map(\.path)) == cutPaths)
        placeAsync(sources, in: dest, move: shouldMove)
        if shouldMove { cutPaths = [] }
    }

    func duplicate(_ ids: Set<FileItem.ID>) {
        guard !ids.isEmpty, activePane.isRealDirectory else { return }
        let sources = ids.sorted().map { URL(fileURLWithPath: $0) }
        placeAsync(sources, in: activePane.current, move: false, suffixCopyLabel: true)
    }

    func makeSymlink(_ ids: Set<FileItem.ID>) {
        guard !ids.isEmpty, activePane.isRealDirectory else { return }
        let folder = activePane.current
        var created: Set<String> = []
        var createdURLs: [URL] = []
        for id in ids.sorted() {
            let src = URL(fileURLWithPath: id)
            let linkURL = uniqueURL("\(src.lastPathComponent) - Shortcut", in: folder)
            do {
                try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: src)
                created.insert(linkURL.path)
                createdURLs.append(linkURL)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        recordCreatedItemsUndo(urls: createdURLs, title: "Create Shortcut (\(itemCount(createdURLs.count)))", icon: "arrowshape.turn.up.left")
        reloadAll()
        if !created.isEmpty { activePane.selection = created }
    }

    func transferToOtherPane(_ ids: Set<FileItem.ID>, move: Bool) {
        guard showDualPane, !ids.isEmpty else { return }
        let dest = inactivePane.current
        guard !VirtualLocation.isVirtual(dest) else {
            errorMessage = "Open a real folder in the other pane first."
            return
        }
        placeAsync(ids.sorted().map { URL(fileURLWithPath: $0) }, in: dest, move: move)
    }

    func transferWithDialog(_ ids: Set<FileItem.ID>, move: Bool) {
        guard !ids.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = move ? "Move Here" : "Copy Here"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        placeAsync(ids.sorted().map { URL(fileURLWithPath: $0) }, in: folder, move: move)
    }

    @discardableResult
    func drop(_ sources: [URL], into folder: URL, moveIfSameVolume: Bool = false) -> Bool {
        guard !VirtualLocation.isVirtual(folder) else { return false }
        let destination = folder.standardizedFileURL.path
        let accepted = sources.filter { source in
            let path = source.standardizedFileURL.path
            return path != destination && !destination.hasPrefix(path + "/")
        }
        guard !accepted.isEmpty else { return false }
        placeAsync(accepted, in: folder, move: moveIfSameVolume)
        return true
    }

    private func placeAsync(_ sources: [URL], in folder: URL, move: Bool, suffixCopyLabel: Bool = false) {
        let kind: TransferJob.Kind = suffixCopyLabel ? .duplicate : (move ? .move : .copy)
        _ = transferManager.enqueue(
            kind: kind,
            sources: sources,
            to: folder,
            suffixCopyLabel: suffixCopyLabel
        )
    }

    // MARK: Trash & Permanent Delete

    func trash(_ ids: Set<FileItem.ID>) {
        guard !ids.isEmpty else { return }
        var trashedPairs: [(original: URL, trashed: URL)] = []
        for id in ids.sorted() {
            let origURL = URL(fileURLWithPath: id)
            var resulting: NSURL?
            do {
                try FileManager.default.trashItem(at: origURL, resultingItemURL: &resulting)
                if let trashedURL = resulting as URL? {
                    trashedPairs.append((origURL, trashedURL))
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        if !trashedPairs.isEmpty {
            var activePairs = trashedPairs
            let label = "Move to Trash (\(itemCount(activePairs.count)))"
            undoJournal.record(
                title: label,
                icon: "trash",
                undo: {
                    for pair in activePairs where itemExistsIncludingBrokenSymlink(pair.trashed) {
                        let restoreTarget = itemExistsIncludingBrokenSymlink(pair.original)
                            ? uniqueURL(pair.original.lastPathComponent, in: pair.original.deletingLastPathComponent())
                            : pair.original
                        try FileManager.default.moveItem(at: pair.trashed, to: restoreTarget)
                    }
                    return "Restored \(itemCount(activePairs.count)) from Trash"
                },
                redo: {
                    var updated: [(original: URL, trashed: URL)] = []
                    for pair in activePairs where itemExistsIncludingBrokenSymlink(pair.original) {
                        var newTrash: NSURL?
                        try FileManager.default.trashItem(at: pair.original, resultingItemURL: &newTrash)
                        if let t = newTrash as URL? {
                            updated.append((pair.original, t))
                        }
                    }
                    activePairs = updated
                    return "Moved \(itemCount(updated.count)) back to Trash"
                }
            )
        }
        reloadAll()
    }

    func confirmPermanentDelete(_ ids: Set<FileItem.ID>) {
        guard !ids.isEmpty else { return }
        pendingPermanentDeleteIDs = ids
    }

    func executePermanentDelete(_ ids: Set<FileItem.ID>) {
        for id in ids {
            do {
                try FileManager.default.removeItem(at: URL(fileURLWithPath: id))
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        pendingPermanentDeleteIDs = nil
        reloadAll()
    }

    // MARK: Compress & Extract Archives (Safe Direct Subprocesses, No Shell)

    func compress(_ ids: Set<FileItem.ID>, format: ArchiveFormat) {
        let names = ids.map { URL(fileURLWithPath: $0).lastPathComponent }.sorted()
        guard let first = names.first, activePane.isRealDirectory else { return }
        let dir = activePane.current
        let baseTitle = names.count == 1 ? (first as NSString).deletingPathExtension : "Archive"
        let archiveURL = uniqueURL("\(baseTitle.isEmpty ? "Archive" : baseTitle).\(format.ext)", in: dir)

        isBusy = true
        operationStatus = "Creating \(archiveURL.lastPathComponent)..."

        Task.detached(priority: .userInitiated) { [weak self] in
            let process = Process()
            process.currentDirectoryURL = dir
            switch format {
            case .zip:
                process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
                process.arguments = ["-qry", archiveURL.path, "--"] + names
            case .tarGz:
                process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
                process.arguments = ["-czf", archiveURL.path, "--"] + names
            case .tar:
                process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
                process.arguments = ["-cf", archiveURL.path, "--"] + names
            }

            var errText: String?
            do {
                try process.run()
                process.waitUntilExit()
                if process.terminationStatus != 0 {
                    errText = "Couldn't create archive \(archiveURL.lastPathComponent)."
                }
            } catch {
                errText = error.localizedDescription
            }

            let finalErr = errText
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isBusy = false
                self.operationStatus = nil
                if let finalErr { self.errorMessage = finalErr }
                self.reloadAll()
                if finalErr == nil {
                    self.activePane.selection = [archiveURL.path]
                }
            }
        }
    }

    func extract(_ ids: Set<FileItem.ID>, intoSubfolder: Bool) {
        let urls = ids.sorted().map { URL(fileURLWithPath: $0) }.filter { FileItem($0).isArchive }
        guard !urls.isEmpty else { return }

        isBusy = true
        operationStatus = "Extracting \(itemCount(urls.count))..."

        Task.detached(priority: .userInitiated) { [weak self] in
            var errText: String?
            var lastDest: URL?

            for archive in urls {
                let parent = archive.deletingLastPathComponent()
                let lower = archive.lastPathComponent.lowercased()
                let folderBase: String
                if lower.hasSuffix(".tar.gz") {
                    folderBase = String(archive.lastPathComponent.dropLast(7))
                } else if lower.hasSuffix(".tar.bz2") {
                    folderBase = String(archive.lastPathComponent.dropLast(8))
                } else if lower.hasSuffix(".tar.xz") {
                    folderBase = String(archive.lastPathComponent.dropLast(7))
                } else {
                    folderBase = archive.deletingPathExtension().lastPathComponent
                }

                let targetDir: URL
                if intoSubfolder {
                    targetDir = uniqueURL(folderBase.isEmpty ? "Extracted" : folderBase, in: parent)
                    try? FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
                } else {
                    targetDir = parent
                }
                lastDest = targetDir

                let process = Process()
                if lower.hasSuffix(".zip") || lower.hasSuffix(".cpgz") || lower.hasSuffix(".cpio") {
                    process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    process.arguments = ["-x", "-k", "--", archive.path, targetDir.path]
                } else {
                    process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
                    process.arguments = ["-xf", archive.path, "-C", targetDir.path]
                }

                do {
                    try process.run()
                    process.waitUntilExit()
                    if process.terminationStatus != 0 {
                        errText = "Failed to extract \(archive.lastPathComponent)."
                    }
                } catch {
                    errText = error.localizedDescription
                }
            }

            let finalErr = errText
            let finalDest = lastDest
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isBusy = false
                self.operationStatus = nil
                if let finalErr { self.errorMessage = finalErr }
                self.reloadAll()
                if intoSubfolder, let finalDest, finalErr == nil {
                    self.activePane.selection = [finalDest.path]
                }
            }
        }
    }

    // MARK: Finder Color Tags & Permissions

    private static func writeTagList(_ names: [String], to id: String) throws {
        let nsURL = URL(fileURLWithPath: id) as NSURL
        nsURL.removeAllCachedResourceValues()
        try nsURL.setResourceValue(names as NSArray, forKey: .tagNamesKey)
        if names.isEmpty {
            try? nsURL.setResourceValue(0, forKey: .labelNumberKey)
            _ = removexattr(id, "com.apple.metadata:_kMDItemUserTags", XATTR_NOFOLLOW)
        }
        nsURL.removeAllCachedResourceValues()
    }

    func toggleTag(_ tag: FinderTag, on ids: Set<FileItem.ID>) {
        guard !ids.isEmpty else { return }
        var snapshots: [(id: String, before: [String], after: [String])] = []

        for id in ids.sorted() {
            let nsURL = URL(fileURLWithPath: id) as NSURL
            nsURL.removeAllCachedResourceValues()
            var existingObj: AnyObject?
            try? nsURL.getResourceValue(&existingObj, forKey: .tagNamesKey)
            let before = (existingObj as? [String]) ?? []
            var after = before
            if after.contains(where: { FinderTag.from(name: $0) == tag }) {
                after.removeAll { FinderTag.from(name: $0) == tag }
            } else {
                after.append(tag.rawValue)
            }
            do {
                try Self.writeTagList(after, to: id)
                snapshots.append((id, before, after))
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        if !snapshots.isEmpty {
            let captured = snapshots
            undoJournal.record(
                title: "Tag \(tag.rawValue) (\(itemCount(captured.count)))",
                icon: "tag.fill",
                undo: {
                    for s in captured { try Self.writeTagList(s.before, to: s.id) }
                    return "Reverted Finder Tags"
                },
                redo: {
                    for s in captured { try Self.writeTagList(s.after, to: s.id) }
                    return "Re-applied Finder Tag \(tag.rawValue)"
                }
            )
        }
        reloadAll()
    }

    func clearTags(on ids: Set<FileItem.ID>) {
        var snapshots: [(id: String, before: [String])] = []
        for id in ids.sorted() {
            let nsURL = URL(fileURLWithPath: id) as NSURL
            nsURL.removeAllCachedResourceValues()
            var existingObj: AnyObject?
            try? nsURL.getResourceValue(&existingObj, forKey: .tagNamesKey)
            let before = (existingObj as? [String]) ?? []
            try? Self.writeTagList([], to: id)
            if !before.isEmpty {
                snapshots.append((id, before))
            }
        }
        if !snapshots.isEmpty {
            let captured = snapshots
            undoJournal.record(
                title: "Clear Finder Tags (\(itemCount(captured.count)))",
                icon: "tag.slash",
                undo: {
                    for s in captured { try Self.writeTagList(s.before, to: s.id) }
                    return "Restored cleared Finder Tags"
                },
                redo: {
                    for s in captured { try Self.writeTagList([], to: s.id) }
                    return "Cleared Finder Tags"
                }
            )
        }
        reloadAll()
    }

    private static func applyPosixAndLock(url: URL, posixMode: Int, isLocked: Bool) throws {
        var unlockVals = URLResourceValues()
        unlockVals.isUserImmutable = false
        var mutableURL = url
        try? mutableURL.setResourceValues(unlockVals)

        try FileManager.default.setAttributes([.posixPermissions: posixMode], ofItemAtPath: url.path)

        if isLocked {
            var lockVals = URLResourceValues()
            lockVals.isUserImmutable = true
            try mutableURL.setResourceValues(lockVals)
        }
    }

    func updatePermissions(for url: URL, posixMode: Int, isLocked: Bool) {
        let previous = FileItem(url)
        let oldMode = previous.posixPermissions & 0o777
        let oldLock = previous.isLocked
        do {
            try Self.applyPosixAndLock(url: url, posixMode: posixMode, isLocked: isLocked)
            undoJournal.record(
                title: "Permissions on \"\(url.lastPathComponent)\"",
                icon: "checkmark.shield",
                undo: {
                    try Self.applyPosixAndLock(url: url, posixMode: oldMode, isLocked: oldLock)
                    return "Restored permissions on \"\(url.lastPathComponent)\""
                },
                redo: {
                    try Self.applyPosixAndLock(url: url, posixMode: posixMode, isLocked: isLocked)
                    return "Re-applied permissions on \"\(url.lastPathComponent)\""
                }
            )
            reloadAll()
            propertiesItem = FileItem(url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Select by Wildcard Pattern

    func selectMatchingPattern(_ pattern: String) {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let regexPattern = "^" + NSRegularExpression.escapedPattern(for: trimmed)
            .replacingOccurrences(of: "\\*", with: ".*")
            .replacingOccurrences(of: "\\?", with: ".") + "$"
        guard let regex = try? NSRegularExpression(pattern: regexPattern, options: [.caseInsensitive]) else { return }

        var matched: Set<String> = []
        for item in activePane.visible {
            let range = NSRange(item.name.startIndex..<item.name.endIndex, in: item.name)
            if regex.firstMatch(in: item.name, options: [], range: range) != nil {
                matched.insert(item.id)
            }
        }
        activePane.selection = matched
    }
}

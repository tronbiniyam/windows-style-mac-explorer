import AppKit
import Foundation
import SwiftUI

// MARK: - Lazy-Loaded Expandable Folder Tree Node

final class FolderTreeNode: ObservableObject, Identifiable {
    let url: URL
    let customTitle: String?
    let depth: Int

    @Published var isExpanded: Bool = false {
        didSet {
            if isExpanded {
                loadChildrenIfNeeded()
                startWatchingIfNeeded()
            } else if depth > 0 {
                stopWatching()
            }
        }
    }
    @Published var children: [FolderTreeNode]?
    @Published var hasSubfolders: Bool = true
    private var watcher: DirectoryWatcher?
    private var lastShowHidden: Bool = false

    var id: String { "\(depth):\(url.path)" }

    var title: String {
        customTitle ?? displayName(url)
    }

    init(url: URL, customTitle: String? = nil, depth: Int = 0, autoExpand: Bool = false) {
        self.url = url
        self.customTitle = customTitle
        self.depth = depth
        if autoExpand {
            self.isExpanded = true
            loadChildrenIfNeeded()
            startWatchingIfNeeded()
        } else {
            self.hasSubfolders = Self.quickCheckHasSubfolders(at: url)
            // Keep lightweight watcher on top-level sidebar roots so disclosure '>' arrows appear immediately
            if depth == 0 {
                startWatchingIfNeeded()
            }
        }
    }

    deinit {
        stopWatching()
    }

    private func startWatchingIfNeeded() {
        guard watcher == nil else { return }
        watcher = DirectoryWatcher(
            url: url,
            watchSubtree: false,
            debounceInterval: 0.18,
            onRootDeleted: { [weak self] in
                guard let self else { return }
                self.children = []
                self.hasSubfolders = false
                self.stopWatching()
            },
            onChange: { [weak self] in
                guard let self else { return }
                if self.isExpanded || self.children != nil {
                    self.loadChildrenIfNeeded(force: true, showHidden: self.lastShowHidden)
                } else {
                    let hasSubs = Self.quickCheckHasSubfolders(at: self.url)
                    if self.hasSubfolders != hasSubs {
                        self.hasSubfolders = hasSubs
                    }
                }
            }
        )
    }

    private func stopWatching() {
        watcher?.stop()
        watcher = nil
    }

    private static func quickCheckHasSubfolders(at url: URL) -> Bool {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants, .skipsPackageDescendants]
        ) else { return false }

        for case let child as URL in enumerator {
            if let v = try? child.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
               v.isDirectory == true && v.isPackage != true {
                return true
            }
        }
        return false
    }

    func loadChildrenIfNeeded(force: Bool = false, showHidden: Bool = false) {
        lastShowHidden = showHidden
        guard force || children == nil else { return }
        let opts: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
            options: opts
        ) else {
            children = []
            hasSubfolders = false
            return
        }

        let folders = urls.filter { candidate in
            let v = try? candidate.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            return v?.isDirectory == true && v?.isPackage != true
        }
        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        // Reuse existing FolderTreeNode instances by path so open child branches never collapse on refresh!
        var existingByPath: [String: FolderTreeNode] = [:]
        for existing in (children ?? []) {
            existingByPath[existing.url.standardizedFileURL.path] = existing
        }

        let updated = folders.map { folderURL -> FolderTreeNode in
            let key = folderURL.standardizedFileURL.path
            return existingByPath[key] ?? FolderTreeNode(url: folderURL, depth: depth + 1)
        }

        let oldPaths = (children ?? []).map { $0.url.standardizedFileURL.path }
        let newPaths = updated.map { $0.url.standardizedFileURL.path }
        if children == nil || oldPaths != newPaths {
            children = updated
        }
        let hasSubs = !updated.isEmpty
        if hasSubfolders != hasSubs {
            hasSubfolders = hasSubs
        }
    }

    func refreshRecursively(showHidden: Bool) {
        if isExpanded || children != nil {
            loadChildrenIfNeeded(force: true, showHidden: showHidden)
            children?.forEach { $0.refreshRecursively(showHidden: showHidden) }
        } else {
            hasSubfolders = Self.quickCheckHasSubfolders(at: url)
        }
    }
}

// MARK: - Recursive Expandable Tree Row View

struct FolderTreeRowView: View {
    @ObservedObject var node: FolderTreeNode
    @ObservedObject var workspace: WorkspaceModel
    @State private var isDropTargeted = false
    @State private var isHovered = false

    private var isSelected: Bool {
        workspace.activePane.current.standardizedFileURL.path == node.url.standardizedFileURL.path
    }

    private var rowFillColor: Color {
        if isDropTargeted { return windowsBlue.opacity(0.26) }
        if isSelected { return windowsBlue.opacity(0.15) }
        if isHovered { return Color.primary.opacity(0.055) }
        return Color.clear
    }

    private var rowHeader: some View {
        HStack(spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    node.loadChildrenIfNeeded(showHidden: workspace.activePane.showHidden)
                    node.isExpanded.toggle()
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(isSelected ? windowsBlue : .secondary)
                    .rotationEffect(.degrees(node.isExpanded ? 90 : 0))
                    .frame(width: 15, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(node.hasSubfolders ? 1 : 0)
            .disabled(!node.hasSubfolders)

            Button {
                workspace.activePane.go(to: node.url)
            } label: {
                HStack(spacing: 7) {
                    FileIcon(url: node.url, size: 16)
                    Text(node.title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.88))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, CGFloat(node.depth) * 14 + 4)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(rowFillColor))
        .overlay(alignment: .leading) {
            if isSelected {
                Capsule()
                    .fill(fluentAccentGradient)
                    .frame(width: 3, height: 15)
                    .padding(.leading, 2)
            }
        }
        .onHover { isHovered = $0 }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .background(
            RightClickAnchor(priority: 10) {
                NativeMenus.makeSidebarFolderMenu(node: node, workspace: workspace)
            }
        )
    }

    @ViewBuilder
    private var rowContextMenu: some View {
        Group {
            Button { workspace.activePane.go(to: node.url) } label: { Label("Open", systemImage: "folder") }
            Button { workspace.activePane.newTab(at: node.url) } label: { Label("Open in New Tab", systemImage: "plus.square.on.square") }
            if workspace.showDualPane {
                Button { workspace.inactivePane.go(to: node.url) } label: { Label("Open in Other Pane", systemImage: "rectangle.split.2x1") }
            }
            Divider()
            Button {
                workspace.newFolder(in: node.url)
                node.loadChildrenIfNeeded(force: true, showHidden: workspace.activePane.showHidden)
                node.isExpanded = true
            } label: {
                Label("New Subfolder", systemImage: "folder.badge.plus")
            }
            Button { workspace.pin([node.url.path]) } label: { Label("Pin to Quick access", systemImage: "pin") }
        }
        Group {
            Divider()
            Button { workspace.openTerminal(at: node.url) } label: { Label("Open Terminal Here", systemImage: "terminal") }
            Button { workspace.copyPaths([node.url.path]) } label: { Label("Copy Path", systemImage: "link") }
            Button { workspace.revealInFinder([node.url.path]) } label: { Label("Show in Finder", systemImage: "macwindow") }
            Divider()
            Button { workspace.showProperties([node.url.path]) } label: { Label("Properties", systemImage: "info.circle") }
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let valid = providers.filter { $0.hasItemConformingToTypeIdentifier("public.file-url") }
        guard !valid.isEmpty else { return false }
        Task { @MainActor in
            var urls: [URL] = []
            for p in valid {
                if let u = await p.loadFileURL() { urls.append(u) }
            }
            workspace.drop(urls, into: node.url)
        }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            rowHeader
            if node.isExpanded, let children = node.children {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(children) { child in
                        FolderTreeRowView(node: child, workspace: workspace)
                    }
                }
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 1)
                        .padding(.leading, CGFloat(node.depth) * 14 + 11)
                        .padding(.vertical, 2)
                }
            }
        }
    }
}

// MARK: - Full Left Sidebar Navigation Pane

struct NavigationPane: View {
    @ObservedObject var workspace: WorkspaceModel

    @State private var quickAccessExpanded = true
    @State private var userFoldersExpanded = true
    @State private var drivesExpanded = true
    @State private var tagsExpanded = false

    @State private var homeRootNodes: [FolderTreeNode] = []
    @State private var volumeNodes: [(volume: VolumeInfo, node: FolderTreeNode)] = []
    @State private var iCloudNode: FolderTreeNode?

    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private static let iCloudDrive = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Group {
                    sidebarSectionHeader(title: "Quick access", icon: "star.fill", color: .yellow, expanded: $quickAccessExpanded)
                    if quickAccessExpanded {
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(workspace.pinned, id: \.self) { path in
                                let url = URL(fileURLWithPath: path)
                                quickAccessRow(url: url, path: path)
                            }
                        }
                        .padding(.leading, 8)
                    }
                    Divider().padding(.vertical, 2)
                }

                Group {
                    thisPCHeaderRow
                    if userFoldersExpanded {
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(homeRootNodes) { node in
                                FolderTreeRowView(node: node, workspace: workspace)
                            }
                        }
                        .padding(.leading, 6)
                    }

                    if let iCloudNode {
                        Divider().padding(.vertical, 2)
                        FolderTreeRowView(node: iCloudNode, workspace: workspace)
                    }
                    Divider().padding(.vertical, 2)
                }

                Group {
                    sidebarSectionHeader(title: "Devices and drives", icon: "internaldrive", color: windowsBlue, expanded: $drivesExpanded)
                    if drivesExpanded {
                        VStack(alignment: .leading, spacing: 2) {
                            iPhoneCopierSidebarRow
                            ForEach(workspace.deviceCopier.connectedDevices) { dev in
                                connectedIOSDeviceSidebarRow(dev)
                            }
                            ForEach(volumeNodes, id: \.volume.id) { entry in
                                HStack(alignment: .top, spacing: 2) {
                                    FolderTreeRowView(node: entry.node, workspace: workspace)
                                    if entry.volume.isRemovable {
                                        Button {
                                            workspace.ejectVolume(entry.volume.url)
                                        } label: {
                                            Image(systemName: "eject.fill")
                                                .font(.system(size: 10))
                                                .foregroundStyle(.secondary)
                                                .padding(4)
                                        }
                                        .buttonStyle(.plain)
                                        .help("Eject \(entry.volume.name)")
                                    }
                                }
                            }
                        }
                        .padding(.leading, 6)
                    }
                    Divider().padding(.vertical, 2)
                }

                Group {
                    sidebarSectionHeader(title: "Finder Tags", icon: "tag.fill", color: .secondary, expanded: $tagsExpanded)
                    if tagsExpanded {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(FinderTag.allCases) { tag in
                                finderTagRow(tag)
                            }
                        }
                        .padding(.leading, 10)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .onAppear(perform: buildInitialTrees)
        .onChange(of: workspace.treeRefreshToken) { _ in
            refreshTrees()
        }
    }

    private var thisPCHeaderRow: some View {
        HStack(spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    userFoldersExpanded.toggle()
                }
            } label: {
                Image(systemName: userFoldersExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 14, height: 18)
            }
            .buttonStyle(.plain)

            Button {
                workspace.activePane.go(to: VirtualLocation.thisPCURL)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "desktopcomputer")
                        .foregroundStyle(windowsBlue)
                    Text("This PC")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                }
                .padding(.vertical, 3)
                .padding(.horizontal, 4)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(workspace.activePane.isThisPC ? windowsBlue.opacity(0.18) : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func finderTagRow(_ tag: FinderTag) -> some View {
        let tagURL = VirtualLocation.tagURL(tag)
        let active = workspace.activePane.activeTagFilter == tag
        return Button {
            workspace.activePane.go(to: tagURL)
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(tag.color)
                    .frame(width: 10, height: 10)
                Text(tag.rawValue)
                    .font(.system(size: 12))
                Spacer()
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(active ? windowsBlue.opacity(0.18) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var iPhoneCopierSidebarRow: some View {
        let isSelected = workspace.activePane.isIPhoneCopier
        return Button {
            workspace.openIPhoneCopier()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "iphone.and.arrow.forward")
                    .font(.system(size: 13))
                    .foregroundStyle(windowsBlue)
                    .frame(width: 16)
                Text("iPhone & Storage Copier")
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 4)
                switch workspace.deviceCopier.runState {
                case .copying:
                    let pct = workspace.deviceCopier.bytesTargetTotal > 0
                        ? Int((Double(workspace.deviceCopier.bytesCopiedTotal) / Double(workspace.deviceCopier.bytesTargetTotal)) * 100)
                        : 0
                    Text("\(pct)%")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(windowsBlue)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(windowsBlue.opacity(0.14)))
                case .interrupted:
                    Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.orange)
                default:
                    EmptyView()
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? windowsBlue.opacity(0.16) : Color.clear)
            )
            .overlay(alignment: .leading) {
                if isSelected {
                    Capsule()
                        .fill(fluentAccentGradient)
                        .frame(width: 3, height: 14)
                        .padding(.leading, 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func connectedIOSDeviceSidebarRow(_ dev: ConnectedIOSDevice) -> some View {
        let isSelected = workspace.activePane.isIPhoneCopier && workspace.deviceCopier.selectedDeviceID == dev.id && !workspace.deviceCopier.selectedSourceModeIsFolder
        return Button {
            workspace.openIPhoneCopier(selectingDeviceID: dev.id)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "iphone")
                    .font(.system(size: 13))
                    .foregroundStyle(.green)
                    .frame(width: 16)
                Text(dev.name)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if dev.isLocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                } else if !dev.items.isEmpty {
                    Text("\(dev.items.count)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .padding(.leading, 10)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? windowsBlue.opacity(0.15) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func sidebarSectionHeader(title: String, icon: String, color: Color, expanded: Binding<Bool>) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.14)) {
                expanded.wrappedValue.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: expanded.wrappedValue ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 12)
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @State private var hoveredPinPath: String?

    private func quickAccessRow(url: URL, path: String) -> some View {
        let isSelected = workspace.activePane.current.standardizedFileURL.path == url.standardizedFileURL.path
        let isHovered = hoveredPinPath == path
        return Button {
            workspace.activePane.go(to: url)
        } label: {
            HStack(spacing: 7) {
                FileIcon(url: url, size: 16)
                Text(displayName(url))
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer()
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .rotationEffect(.degrees(45))
                    .foregroundStyle(isSelected ? windowsBlue : .secondary.opacity(0.55))
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? windowsBlue.opacity(0.15) : (isHovered ? Color.primary.opacity(0.055) : Color.clear))
            )
            .overlay(alignment: .leading) {
                if isSelected {
                    Capsule()
                        .fill(fluentAccentGradient)
                        .frame(width: 3, height: 14)
                        .padding(.leading, 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            hoveredPinPath = inside ? path : (hoveredPinPath == path ? nil : hoveredPinPath)
        }
        .contextMenu {
            Button("Open") { workspace.activePane.go(to: url) }
            Button("Open in New Tab") { workspace.activePane.newTab(at: url) }
            Divider()
            Button("Unpin from Quick access") { workspace.unpin(path) }
            Button("Open Terminal Here") { workspace.openTerminal(at: url) }
            Button("Show in Finder") { workspace.revealInFinder([path]) }
        }
    }

    private func buildInitialTrees() {
        guard homeRootNodes.isEmpty else { return }
        let candidates: [(URL, String?)] = [
            (Self.home, Self.home.lastPathComponent),
            (Self.home.appendingPathComponent("Desktop"), nil),
            (Self.home.appendingPathComponent("Documents"), nil),
            (Self.home.appendingPathComponent("Downloads"), nil),
            (Self.home.appendingPathComponent("Pictures"), nil),
            (Self.home.appendingPathComponent("Music"), nil),
            (Self.home.appendingPathComponent("Movies"), nil),
            (URL(fileURLWithPath: "/Applications"), "Applications"),
        ]
        homeRootNodes = candidates
            .filter { FileManager.default.fileExists(atPath: $0.0.path) }
            .map { FolderTreeNode(url: $0.0, customTitle: $0.1, depth: 0) }

        if FileManager.default.fileExists(atPath: Self.iCloudDrive.path) {
            iCloudNode = FolderTreeNode(url: Self.iCloudDrive, customTitle: "iCloud Drive", depth: 0)
        }

        rebuildVolumes()
    }

    private func rebuildVolumes() {
        let vols = VolumeInfo.mountedVolumes()
        volumeNodes = vols.map { vol in
            if let existing = volumeNodes.first(where: { $0.volume.id == vol.id }) {
                existing.node.refreshRecursively(showHidden: workspace.activePane.showHidden)
                return (vol, existing.node)
            }
            return (vol, FolderTreeNode(url: vol.url, customTitle: vol.name, depth: 0))
        }
    }

    private func refreshTrees() {
        let hidden = workspace.activePane.showHidden
        homeRootNodes.forEach { $0.refreshRecursively(showHidden: hidden) }
        iCloudNode?.refreshRecursively(showHidden: hidden)
        rebuildVolumes()
    }
}


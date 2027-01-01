import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Single Explorer Pane Container

struct ExplorerPaneContainerView: View {
    @ObservedObject var workspace: WorkspaceModel
    @ObservedObject var pane: ExplorerPane
    let isSecondary: Bool

    private var isActive: Bool {
        workspace.showDualPane ? (workspace.activePaneIsSecondary == isSecondary) : true
    }

    private func activate() {
        if workspace.showDualPane {
            workspace.activePaneIsSecondary = isSecondary
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PaneTabBar(
                pane: pane,
                isActivePane: isActive,
                showActiveIndicator: workspace.showDualPane,
                onActivate: activate
            )
            Divider()
            PaneAddressAndSearchRow(pane: pane, onActivate: activate)
            Divider()

            Group {
                if pane.isThisPC {
                    ThisPCDashboardView(workspace: workspace, pane: pane, onActivate: activate)
                } else if pane.isIPhoneCopier {
                    IPhoneCopierDashboardView(workspace: workspace, copier: workspace.deviceCopier)
                } else {
                    switch pane.viewMode {
                    case .details:
                        DetailsTableView(workspace: workspace, pane: pane, onActivate: activate)
                    case .largeIcons:
                        IconGridView(workspace: workspace, pane: pane, iconSize: 72, cellWidth: 112, onActivate: activate)
                    case .mediumIcons:
                        IconGridView(workspace: workspace, pane: pane, iconSize: 44, cellWidth: 92, onActivate: activate)
                    case .tiles:
                        TilesGridView(workspace: workspace, pane: pane, onActivate: activate)
                    case .columns:
                        MillerColumnsView(workspace: workspace, pane: pane, onActivate: activate)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(
            Rectangle()
                .strokeBorder(
                    (workspace.showDualPane && isActive) ? windowsBlue.opacity(0.45) : Color.clear,
                    lineWidth: 1.5
                )
                .allowsHitTesting(false)
        )
        .onCommand(#selector(NSText.cut(_:))) {
            activate()
            workspace.copy(pane.selection, cut: true)
        }
        .onCommand(#selector(NSText.copy(_:))) {
            activate()
            workspace.copy(pane.selection, cut: false)
        }
        .onCommand(#selector(NSText.paste(_:))) {
            activate()
            workspace.paste(into: pane.current)
        }
        .onDeleteCommand {
            activate()
            workspace.trash(pane.selection)
        }
    }
}

// MARK: - 1. Windows "This PC" Dashboard View (Folders + Storage Capacity Bars)

struct ThisPCDashboardView: View {
    @ObservedObject var workspace: WorkspaceModel
    @ObservedObject var pane: ExplorerPane
    let onActivate: () -> Void

    @State private var foldersExpanded = true
    @State private var portableExpanded = true
    @State private var drivesExpanded = true
    @State private var selectedPlace: String?
    @State private var hoveredPlace: String?

    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private var userPlaces: [URL] {
        [
            Self.home.appendingPathComponent("Desktop"),
            Self.home.appendingPathComponent("Documents"),
            Self.home.appendingPathComponent("Downloads"),
            Self.home.appendingPathComponent("Pictures"),
            Self.home.appendingPathComponent("Music"),
            Self.home.appendingPathComponent("Movies"),
            URL(fileURLWithPath: "/Applications"),
            Self.home,
        ].filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    var body: some View {
        let volumes = VolumeInfo.mountedVolumes()
        let primaryVol = volumes.first

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Hero Banner Card
                HStack(spacing: 16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(fluentAccentGradient.opacity(0.15))
                            .frame(width: 52, height: 52)
                        Image(systemName: "desktopcomputer")
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(windowsBlue)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(Host.current().localizedName ?? "This Mac")
                            .font(.system(size: 16, weight: .bold))
                        if let primaryVol, primaryVol.totalBytes > 0 {
                            Text("\(volumes.count) drive\(volumes.count == 1 ? "" : "s") • \(primaryVol.availableBytes.formatted(.byteCount(style: .file))) available on \(primaryVol.name)")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )

                // Folders Section
                DisclosureGroup(isExpanded: $foldersExpanded) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 180, maximum: 230), spacing: 12)], spacing: 12) {
                        ForEach(userPlaces, id: \.path) { url in
                            let isSelected = selectedPlace == url.path
                            let isHovered = hoveredPlace == url.path
                            HStack(spacing: 12) {
                                FileIcon(url: url, size: 38)
                                    .scaleEffect(isHovered ? 1.06 : 1.0)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(displayName(url))
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .lineLimit(1)
                                    Text(url.path == "/Applications" ? "Installed Apps" : "Quick Folder")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(11)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(
                                        isSelected
                                            ? windowsBlue.opacity(0.16)
                                            : (isHovered ? Color(nsColor: .controlBackgroundColor).opacity(0.95) : Color(nsColor: .controlBackgroundColor).opacity(0.65))
                                    )
                                    .shadow(color: .black.opacity(isHovered ? 0.08 : 0.03), radius: isHovered ? 5 : 2, y: isHovered ? 2 : 1)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? windowsBlue : (isHovered ? windowsBlue.opacity(0.35) : Color.primary.opacity(0.08)),
                                        lineWidth: isSelected ? 1.4 : 1
                                    )
                            )
                            .contentShape(Rectangle())
                            .onHover { inside in
                                withAnimation(.easeOut(duration: 0.14)) {
                                    hoveredPlace = inside ? url.path : (hoveredPlace == url.path ? nil : hoveredPlace)
                                }
                            }
                            .onTapGesture {
                                onActivate()
                                selectedPlace = url.path
                                if workspace.clickTracker.registerClick(id: "thispc:\(url.path)") {
                                    pane.go(to: url)
                                }
                            }
                            .contextMenu {
                                Button("Open") { pane.go(to: url) }
                                Button("Open in New Tab") { pane.newTab(at: url) }
                                Button("Pin to Quick access") { workspace.pin([url.path]) }
                                Divider()
                                Button("Open Terminal Here") { workspace.openTerminal(at: url) }
                                Button("Properties") { workspace.showProperties([url.path]) }
                            }
                        }
                    }
                    .padding(.top, 10)
                } label: {
                    HStack(spacing: 6) {
                        Text("Folders")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("\(userPlaces.count)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(windowsBlue)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(windowsBlue.opacity(0.12)))
                    }
                }

                // Portable Devices & Resumable Copier Section (iPhone / iPad USB + Any Storage Drive!)
                DisclosureGroup(isExpanded: $portableExpanded) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 280, maximum: 360), spacing: 14)], spacing: 14) {
                        // Always-available Resumable iPhone & Storage Copier Launcher Card
                        let copierHovered = hoveredPlace == "portable:copier"
                        HStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(fluentAccentGradient.opacity(0.16))
                                    .frame(width: 46, height: 46)
                                Image(systemName: "iphone.and.arrow.forward")
                                    .font(.system(size: 21, weight: .semibold))
                                    .foregroundStyle(windowsBlue)
                            }
                            .scaleEffect(copierHovered ? 1.05 : 1.0)

                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("iPhone & Storage Copier")
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)
                                    Spacer()
                                    Text("Auto-Resume")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(windowsBlue)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(Capsule().fill(windowsBlue.opacity(0.12)))
                                }
                                Text("Copy photos, videos & files from iPhone or any drive to Mac / SSD with live MB/s progress & mid-file byte resume.")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(copierHovered ? Color(nsColor: .controlBackgroundColor).opacity(0.96) : Color(nsColor: .controlBackgroundColor).opacity(0.68))
                                .shadow(color: .black.opacity(copierHovered ? 0.08 : 0.03), radius: copierHovered ? 5 : 2, y: copierHovered ? 2 : 1)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(copierHovered ? windowsBlue.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                        .onHover { inside in
                            withAnimation(.easeOut(duration: 0.14)) {
                                hoveredPlace = inside ? "portable:copier" : (hoveredPlace == "portable:copier" ? nil : hoveredPlace)
                            }
                        }
                        .onTapGesture {
                            onActivate()
                            pane.go(to: VirtualLocation.iPhoneCopierURL)
                        }

                        // Any Live Connected USB iPhones / iPads
                        ForEach(workspace.deviceCopier.connectedDevices) { dev in
                            let devKey = "ios:\(dev.id)"
                            let isDevHovered = hoveredPlace == devKey
                            HStack(spacing: 14) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(Color.green.opacity(0.14))
                                        .frame(width: 46, height: 46)
                                    Image(systemName: "iphone")
                                        .font(.system(size: 22, weight: .medium))
                                        .foregroundStyle(.green)
                                }
                                .scaleEffect(isDevHovered ? 1.05 : 1.0)

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(dev.name)
                                            .font(.system(size: 13, weight: .semibold))
                                            .lineLimit(1)
                                        Spacer()
                                        if let bat = dev.batteryLevel {
                                            Text("\(bat)%")
                                                .font(.system(size: 10, weight: .semibold))
                                                .foregroundStyle(.green)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1.5)
                                                .background(Capsule().fill(Color.green.opacity(0.14)))
                                        }
                                    }
                                    Text(dev.statusMessage)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(dev.isLocked ? .orange : .secondary)
                                        .lineLimit(2)
                                }
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isDevHovered ? Color(nsColor: .controlBackgroundColor).opacity(0.96) : Color(nsColor: .controlBackgroundColor).opacity(0.68))
                                    .shadow(color: .black.opacity(isDevHovered ? 0.08 : 0.03), radius: isDevHovered ? 5 : 2, y: isDevHovered ? 2 : 1)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(isDevHovered ? Color.green.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                            .onHover { inside in
                                withAnimation(.easeOut(duration: 0.14)) {
                                    hoveredPlace = inside ? devKey : (hoveredPlace == devKey ? nil : hoveredPlace)
                                }
                            }
                            .onTapGesture {
                                onActivate()
                                workspace.openIPhoneCopier(selectingDeviceID: dev.id)
                            }
                        }
                    }
                    .padding(.top, 10)
                } label: {
                    HStack(spacing: 6) {
                        Text("Portable Devices & Resumable Copier")
                            .font(.system(size: 13.5, weight: .semibold))
                        if !workspace.deviceCopier.connectedDevices.isEmpty {
                            Text("\(workspace.deviceCopier.connectedDevices.count) USB connected")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.green)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.green.opacity(0.14)))
                        }
                    }
                }

                // Devices and Drives Section (With Gradient Storage Bars!)
                DisclosureGroup(isExpanded: $drivesExpanded) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 280, maximum: 360), spacing: 14)], spacing: 14) {
                        ForEach(volumes) { vol in
                            let isSelected = selectedPlace == vol.id
                            let isHovered = hoveredPlace == vol.id
                            HStack(spacing: 14) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: vol.url.path))
                                    .resizable()
                                    .interpolation(.high)
                                    .scaledToFit()
                                    .frame(width: 46, height: 46)
                                    .scaleEffect(isHovered ? 1.05 : 1.0)

                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(vol.name)
                                            .font(.system(size: 13, weight: .semibold))
                                            .lineLimit(1)
                                        Text(vol.formatDescription)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(Capsule().fill(Color.primary.opacity(0.06)))
                                        Spacer()
                                        if vol.totalBytes > 0 {
                                            Text("\(Int(vol.usedFraction * 100))%")
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(vol.isLowSpace ? .red : windowsBlue)
                                        }
                                        if vol.isRemovable {
                                            Button {
                                                workspace.ejectVolume(vol.url)
                                            } label: {
                                                Image(systemName: "eject.fill")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                            .help("Eject \(vol.name)")
                                        }
                                    }

                                    // Modern Pill Storage Capacity Bar
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule()
                                                .fill(Color.primary.opacity(0.09))
                                            Capsule()
                                                .fill(vol.isLowSpace ? storageWarnGradient : storageSafeGradient)
                                                .frame(width: max(6, geo.size.width * vol.usedFraction))
                                        }
                                    }
                                    .frame(height: 9)

                                    if vol.totalBytes > 0 {
                                        Text("\(vol.availableBytes.formatted(.byteCount(style: .file))) free of \(vol.totalBytes.formatted(.byteCount(style: .file)))")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text(vol.formatDescription)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(
                                        isSelected
                                            ? windowsBlue.opacity(0.16)
                                            : (isHovered ? Color(nsColor: .controlBackgroundColor).opacity(0.95) : Color(nsColor: .controlBackgroundColor).opacity(0.65))
                                    )
                                    .shadow(color: .black.opacity(isHovered ? 0.08 : 0.03), radius: isHovered ? 5 : 2, y: isHovered ? 2 : 1)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? windowsBlue : (isHovered ? windowsBlue.opacity(0.35) : Color.primary.opacity(0.08)),
                                        lineWidth: isSelected ? 1.4 : 1
                                    )
                            )
                            .contentShape(Rectangle())
                            .onHover { inside in
                                withAnimation(.easeOut(duration: 0.14)) {
                                    hoveredPlace = inside ? vol.id : (hoveredPlace == vol.id ? nil : hoveredPlace)
                                }
                            }
                            .onTapGesture {
                                onActivate()
                                selectedPlace = vol.id
                                if workspace.clickTracker.registerClick(id: "vol:\(vol.id)") {
                                    pane.go(to: vol.url)
                                }
                            }
                            .contextMenu {
                                Button("Open") { pane.go(to: vol.url) }
                                Button("Open in New Tab") { pane.newTab(at: vol.url) }
                                if vol.isRemovable {
                                    Divider()
                                    Button("Eject \"\(vol.name)\"") { workspace.ejectVolume(vol.url) }
                                }
                                Divider()
                                Button("Open Terminal Here") { workspace.openTerminal(at: vol.url) }
                                Button("Properties") { workspace.showProperties([vol.url.path]) }
                            }
                        }
                    }
                    .padding(.top, 10)
                } label: {
                    HStack(spacing: 6) {
                        Text("Devices and drives")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("\(volumes.count)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(windowsBlue)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(windowsBlue.opacity(0.12)))
                    }
                }
            }
            .padding(20)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}

// MARK: - 2. Details Table View

struct DetailsTableView: View {
    @ObservedObject var workspace: WorkspaceModel
    @ObservedObject var pane: ExplorerPane
    let onActivate: () -> Void

    @State private var hoveredItem: FileItem.ID?
    @State private var dropTarget: FileItem.ID?
    @State private var droppingIntoCurrent = false

    var body: some View {
        Table(of: FileItem.self, selection: $pane.selection, sortOrder: $pane.sortOrder) {
            TableColumn("Name", value: \.name) { item in
                rowCell(item) {
                    HStack(spacing: 6) {
                        if pane.showCheckboxes {
                            Toggle("", isOn: Binding(
                                get: { pane.selection.contains(item.id) },
                                set: { checked in
                                    onActivate()
                                    if checked {
                                        pane.selection.insert(item.id)
                                    } else {
                                        pane.selection.remove(item.id)
                                    }
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                        }

                        ZStack(alignment: .bottomLeading) {
                            FileIcon(url: item.url, size: 17, isFolder: item.isFolder)
                                .scaleEffect(hoveredItem == item.id ? 1.08 : 1)
                            if item.isSymlink {
                                Image(systemName: "arrow.up.forward.square.fill")
                                    .font(.system(size: 8))
                                    .foregroundStyle(.primary)
                            } else if item.isLocked {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 8))
                                    .foregroundStyle(.orange)
                            }
                        }

                        Text(formattedDisplayName(for: item))
                            .lineLimit(1)
                            .truncationMode(.middle)

                        if !item.tags.isEmpty {
                            HStack(spacing: -2) {
                                ForEach(item.tags) { tag in
                                    Circle()
                                        .fill(tag.color)
                                        .frame(width: 9, height: 9)
                                        .overlay(Circle().strokeBorder(Color(nsColor: .textBackgroundColor), lineWidth: 1))
                                }
                            }
                        }
                    }
                    .opacity(workspace.cutPaths.contains(item.id) ? 0.48 : 1)
                }
            }
            .width(min: 200, ideal: 320)

            TableColumn("Date modified", value: \.modified) { item in
                rowCell(item) {
                    Text(item.modified.formatted(date: .numeric, time: .shortened))
                        .foregroundStyle(.secondary)
                }
            }
            .width(min: 110, ideal: 145)

            TableColumn("Type", value: \.kind) { item in
                rowCell(item) {
                    Text(item.kind)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .width(min: 90, ideal: 140)

            TableColumn("Size", value: \.size) { item in
                rowCell(item, alignment: .trailing) {
                    Text(item.isFolder ? "" : item.size.formatted(.byteCount(style: .file)))
                        .foregroundStyle(.secondary)
                }
            }
            .width(min: 65, ideal: 85)

            TableColumn("Permissions", value: \.permissionsString) { item in
                rowCell(item) {
                    Text(item.permissionsString)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.primary.opacity(0.05)))
                }
            }
            .width(min: 80, ideal: 105)
        } rows: {
            ForEach(pane.visible) { item in
                TableRow(item)
                    .itemProvider {
                        NSItemProvider(contentsOf: item.url) ?? NSItemProvider()
                    }
            }
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .onChange(of: pane.selection) { _ in
            onActivate()
        }
        .overlay {
            if pane.visible.isEmpty && !pane.isSearching {
                VStack(spacing: 10) {
                    Image(systemName: pane.search.isEmpty ? "folder" : "magnifyingglass")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(.secondary.opacity(0.55))
                    Text(pane.search.isEmpty ? "This folder is empty" : "No items match your search")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $droppingIntoCurrent) { providers in
            acceptDrop(providers, into: pane.current)
        }
        .background(
            RightClickAnchor(priority: 1, onBeforePopup: { onActivate() }) {
                NativeMenus.makeBackgroundContextMenu(workspace: workspace, pane: pane)
            }
        )
        .overlay {
            if droppingIntoCurrent && pane.isRealDirectory {
                RoundedRectangle(cornerRadius: 4)
                    .stroke(windowsBlue, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .contextMenu(forSelectionType: FileItem.ID.self) { _ in
            EmptyView()
        } primaryAction: { ids in
            onActivate()
            workspace.open(ids, in: pane)
        }
    }

    private func formattedDisplayName(for item: FileItem) -> String {
        if pane.showExtensions || item.isFolder {
            return item.name
        }
        let stripped = (item.name as NSString).deletingPathExtension
        return stripped.isEmpty ? item.name : stripped
    }

    private func rowCell<Content: View>(
        _ item: FileItem,
        alignment: Alignment = .leading,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .padding(.horizontal, 4)
            .background {
                RoundedRectangle(cornerRadius: 3)
                    .fill(windowsBlue.opacity(
                        dropTarget == item.id ? 0.24 :
                            (hoveredItem == item.id && !pane.selection.contains(item.id)) ? 0.10 : 0
                    ))
                RightClickAnchor(priority: 10, onBeforePopup: {
                    onActivate()
                    if !pane.selection.contains(item.id) {
                        pane.selection = [item.id]
                    }
                }) {
                    let targetIDs = pane.selection.contains(item.id) ? pane.selection : [item.id]
                    return NativeMenus.makeItemContextMenu(ids: targetIDs, workspace: workspace, pane: pane)
                }
            }
            .contentShape(Rectangle())
            .onHover { inside in
                if inside {
                    hoveredItem = item.id
                } else if hoveredItem == item.id {
                    hoveredItem = nil
                }
            }
            .animation(.easeOut(duration: 0.12), value: hoveredItem == item.id || dropTarget == item.id)
            .onDrop(of: [.fileURL], isTargeted: Binding(
                get: { dropTarget == item.id },
                set: { targeted in
                    guard item.isFolder else { return }
                    if targeted {
                        dropTarget = item.id
                    } else if dropTarget == item.id {
                        dropTarget = nil
                    }
                }
            )) { providers in
                item.isFolder && acceptDrop(providers, into: item.url)
            }
    }

    private func acceptDrop(_ providers: [NSItemProvider], into folder: URL) -> Bool {
        let valid = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !valid.isEmpty else { return false }
        Task { @MainActor in
            var urls: [URL] = []
            for p in valid {
                if let u = await p.loadFileURL() { urls.append(u) }
            }
            workspace.drop(urls, into: folder)
        }
        return true
    }
}

// MARK: - 3. Large & Medium Icons Grid View (With Real Thumbnails + Grouping)

struct IconGridView: View {
    @ObservedObject var workspace: WorkspaceModel
    @ObservedObject var pane: ExplorerPane
    let iconSize: CGFloat
    let cellWidth: CGFloat
    let onActivate: () -> Void

    @State private var hoveredID: String?
    @State private var droppingIntoCurrent = false

    var body: some View {
        let groups = pane.groupedVisibleItems()

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(groups, id: \.title) { group in
                    if !group.title.isEmpty {
                        HStack {
                            Text("\(group.title) (\(group.items.count))")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(windowsBlue)
                            Rectangle().fill(.separator).frame(height: 1)
                        }
                        .padding(.top, 4)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: cellWidth, maximum: cellWidth + 24), spacing: 10)], spacing: 12) {
                        ForEach(group.items) { item in
                            let selected = pane.selection.contains(item.id)
                            VStack(spacing: 6) {
                                ZStack(alignment: .topLeading) {
                                    FileThumbnailView(item: item, size: iconSize)
                                        .frame(width: iconSize, height: iconSize)

                                    if pane.showCheckboxes && (selected || hoveredID == item.id) {
                                        Image(systemName: selected ? "checkmark.square.fill" : "square")
                                            .foregroundStyle(selected ? windowsBlue : .secondary)
                                            .background(Color(nsColor: .textBackgroundColor))
                                    }
                                }

                                HStack(spacing: 3) {
                                    ForEach(item.tags.prefix(3)) { tag in
                                        Circle().fill(tag.color).frame(width: 7, height: 7)
                                    }
                                    Text(pane.showExtensions || item.isFolder ? item.name : (item.name as NSString).deletingPathExtension)
                                        .font(.system(size: 11.5))
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2)
                                }
                            }
                            .padding(8)
                            .frame(width: cellWidth)
                            .opacity(workspace.cutPaths.contains(item.id) ? 0.48 : 1)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(selected ? windowsBlue.opacity(0.22) : (hoveredID == item.id ? windowsBlue.opacity(0.10) : Color.clear))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(selected ? windowsBlue.opacity(0.75) : Color.clear, lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                            .onHover { inside in
                                if inside { hoveredID = item.id } else if hoveredID == item.id { hoveredID = nil }
                            }
                            .onTapGesture {
                                onActivate()
                                if NSEvent.modifierFlags.contains(.command) {
                                    if pane.selection.contains(item.id) {
                                        pane.selection.remove(item.id)
                                    } else {
                                        pane.selection.insert(item.id)
                                    }
                                } else {
                                    pane.selection = [item.id]
                                    if workspace.clickTracker.registerClick(id: "item:\(item.id)") {
                                        workspace.open([item.id], in: pane)
                                    }
                                }
                            }
                            .onDrag {
                                NSItemProvider(contentsOf: item.url) ?? NSItemProvider()
                            }
                            .background(
                                RightClickAnchor(priority: 10, onBeforePopup: {
                                    onActivate()
                                    if !pane.selection.contains(item.id) {
                                        pane.selection = [item.id]
                                    }
                                }) {
                                    let targetIDs = pane.selection.contains(item.id) ? pane.selection : [item.id]
                                    return NativeMenus.makeItemContextMenu(ids: targetIDs, workspace: workspace, pane: pane)
                                }
                            )
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onActivate()
                        pane.selection = []
                    }
                    .background(
                        RightClickAnchor(priority: 1, onBeforePopup: { onActivate() }) {
                            NativeMenus.makeBackgroundContextMenu(workspace: workspace, pane: pane)
                        }
                    )
            )
        }
        .background(Color(nsColor: .textBackgroundColor))
        .onDrop(of: [.fileURL], isTargeted: $droppingIntoCurrent) { providers in
            let valid = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
            guard !valid.isEmpty else { return false }
            Task { @MainActor in
                var urls: [URL] = []
                for p in valid { if let u = await p.loadFileURL() { urls.append(u) } }
                workspace.drop(urls, into: pane.current)
            }
            return true
        }
    }
}

// MARK: - 4. Windows Tiles View

struct TilesGridView: View {
    @ObservedObject var workspace: WorkspaceModel
    @ObservedObject var pane: ExplorerPane
    let onActivate: () -> Void

    @State private var hoveredID: String?

    var body: some View {
        let groups = pane.groupedVisibleItems()

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(groups, id: \.title) { group in
                    if !group.title.isEmpty {
                        Text("\(group.title) (\(group.items.count))")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(windowsBlue)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 280), spacing: 10)], spacing: 8) {
                        ForEach(group.items) { item in
                            let selected = pane.selection.contains(item.id)
                            HStack(spacing: 10) {
                                FileThumbnailView(item: item, size: 40)
                                    .frame(width: 40, height: 40)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 4) {
                                        Text(item.name)
                                            .font(.system(size: 12, weight: .medium))
                                            .lineLimit(1)
                                        ForEach(item.tags.prefix(3)) { tag in
                                            Circle().fill(tag.color).frame(width: 7, height: 7)
                                        }
                                    }
                                    Text(item.kind)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    if !item.isFolder {
                                        Text(item.size.formatted(.byteCount(style: .file)))
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(8)
                            .opacity(workspace.cutPaths.contains(item.id) ? 0.48 : 1)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(selected ? windowsBlue.opacity(0.22) : (hoveredID == item.id ? windowsBlue.opacity(0.10) : Color.clear))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .strokeBorder(selected ? windowsBlue.opacity(0.75) : Color.clear, lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                            .onHover { inside in
                                if inside { hoveredID = item.id } else if hoveredID == item.id { hoveredID = nil }
                            }
                            .onTapGesture {
                                onActivate()
                                if NSEvent.modifierFlags.contains(.command) {
                                    if pane.selection.contains(item.id) {
                                        pane.selection.remove(item.id)
                                    } else {
                                        pane.selection.insert(item.id)
                                    }
                                } else {
                                    pane.selection = [item.id]
                                    if workspace.clickTracker.registerClick(id: "item:\(item.id)") {
                                        workspace.open([item.id], in: pane)
                                    }
                                }
                            }
                            .onDrag {
                                NSItemProvider(contentsOf: item.url) ?? NSItemProvider()
                            }
                            .background(
                                RightClickAnchor(priority: 10, onBeforePopup: {
                                    onActivate()
                                    if !pane.selection.contains(item.id) {
                                        pane.selection = [item.id]
                                    }
                                }) {
                                    let targetIDs = pane.selection.contains(item.id) ? pane.selection : [item.id]
                                    return NativeMenus.makeItemContextMenu(ids: targetIDs, workspace: workspace, pane: pane)
                                }
                            )
                        }
                    }
                }
            }
            .padding(14)
        }
        .background(
            Color(nsColor: .textBackgroundColor)
                .background(
                    RightClickAnchor(priority: 1, onBeforePopup: { onActivate() }) {
                        NativeMenus.makeBackgroundContextMenu(workspace: workspace, pane: pane)
                    }
                )
        )
    }
}

// MARK: - 5. macOS Finder Miller Columns View

struct MillerColumnsView: View {
    @ObservedObject var workspace: WorkspaceModel
    @ObservedObject var pane: ExplorerPane
    let onActivate: () -> Void

    private var columnDirectories: [URL] {
        guard pane.isRealDirectory else { return [] }
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let cur = pane.current.standardizedFileURL
        if cur.path.hasPrefix(home.path) {
            var chain: [URL] = [home]
            let rel = cur.path.dropFirst(home.path.count)
            var running = home
            for part in rel.split(separator: "/") {
                running = running.appendingPathComponent(String(part))
                chain.append(running)
            }
            return Array(chain.suffix(4))
        } else {
            let parts = cur.pathComponents
            var chain: [URL] = []
            for i in parts.indices {
                chain.append(URL(fileURLWithPath: NSString.path(withComponents: Array(parts[...i]))))
            }
            return Array(chain.suffix(4))
        }
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                let dirs = columnDirectories
                ForEach(dirs.indices, id: \.self) { idx in
                    let dir = dirs[idx]
                    let nextDir: URL? = (idx + 1 < dirs.count) ? dirs[idx + 1] : nil
                    SingleMillerColumn(
                        workspace: workspace,
                        pane: pane,
                        directory: dir,
                        highlightedChildPath: nextDir?.path,
                        isLeafColumn: idx == dirs.count - 1,
                        onActivate: onActivate
                    )
                    .frame(width: 235)
                    Divider()
                }

                // Rightmost Inspector Column when a file is selected
                if pane.selection.count == 1,
                   let selPath = pane.selection.first,
                   let item = pane.items.first(where: { $0.id == selPath }),
                   !item.isFolder {
                    VStack(spacing: 12) {
                        FileThumbnailView(item: item, size: 120)
                            .padding(.top, 20)
                        Text(item.name)
                            .font(.system(size: 13, weight: .semibold))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 10)
                        Text("\(item.kind) • \(item.size.formatted(.byteCount(style: .file)))")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Created: \(item.created.formatted(date: .abbreviated, time: .shortened))")
                            Text("Modified: \(item.modified.formatted(date: .abbreviated, time: .shortened))")
                            Text("Permissions: \(item.permissionsString) (\(item.octalPermissions))")
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)

                        HStack(spacing: 8) {
                            Button("Open") { workspace.open([item.id], in: pane) }
                            Button("Quick Look") { workspace.toggleQuickLook() }
                        }
                        Spacer()
                    }
                    .frame(width: 260)
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
                }
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}

private struct SingleMillerColumn: View {
    @ObservedObject var workspace: WorkspaceModel
    @ObservedObject var pane: ExplorerPane
    let directory: URL
    let highlightedChildPath: String?
    let isLeafColumn: Bool
    let onActivate: () -> Void

    private var entries: [FileItem] {
        if isLeafColumn {
            return pane.visible
        }
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(FileItem.resourceKeys),
            options: pane.showHidden ? [] : .skipsHiddenFiles
        )) ?? []
        let mapped = urls.map(FileItem.init).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        return mapped.filter(\.isFolder) + mapped.filter { !$0.isFolder }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                FileIcon(url: directory, size: 13)
                Text(displayName(directory))
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color(nsColor: .controlBackgroundColor))
            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(entries) { item in
                        let activeInBranch = highlightedChildPath == item.url.standardizedFileURL.path
                        let selectedInLeaf = isLeafColumn && pane.selection.contains(item.id)
                        HStack(spacing: 6) {
                            FileIcon(url: item.url, size: 15, isFolder: item.isFolder)
                            Text(item.name)
                                .font(.system(size: 12))
                                .lineLimit(1)
                            Spacer()
                            ForEach(item.tags.prefix(2)) { tag in
                                Circle().fill(tag.color).frame(width: 7, height: 7)
                            }
                            if item.isFolder {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(
                                    selectedInLeaf ? windowsBlue.opacity(0.24) :
                                        activeInBranch ? windowsBlue.opacity(0.14) : Color.clear
                                )
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            onActivate()
                            if workspace.clickTracker.registerClick(id: "col:\(item.id)") {
                                workspace.open([item.id], in: pane)
                            } else if item.isFolder {
                                pane.go(to: item.url)
                            } else {
                                if !isLeafColumn {
                                    pane.go(to: directory)
                                }
                                pane.selection = [item.id]
                            }
                        }
                        .background(
                            RightClickAnchor(priority: 10, onBeforePopup: { onActivate() }) {
                                NativeMenus.makeItemContextMenu(ids: [item.id], workspace: workspace, pane: pane)
                            }
                        )
                    }
                }
                .padding(4)
            }
        }
    }
}

// MARK: - Rich Context Menus (Windows Explorer + macOS Finder Combined)

struct ItemContextMenu: View {
    @ObservedObject var workspace: WorkspaceModel
    @ObservedObject var pane: ExplorerPane
    let ids: Set<FileItem.ID>

    var body: some View {
        let items = ids.sorted().map { id in
            pane.items.first(where: { $0.id == id }) ?? FileItem(URL(fileURLWithPath: id))
        }
        let single = items.count == 1 ? items.first : nil
        let hasFolder = items.contains(where: \.isFolder)
        let hasArchive = items.contains(where: \.isArchive)

        Group {
            Button { workspace.open(ids, in: pane) } label: {
                Label("Open", systemImage: "arrow.up.forward.app")
            }
            if let single, single.isFolder {
                Button { pane.newTab(at: single.url) } label: {
                    Label("Open in New Tab", systemImage: "plus.square.on.square")
                }
                if workspace.showDualPane {
                    Button { workspace.inactivePane.go(to: single.url) } label: {
                        Label("Open in Other Pane", systemImage: "rectangle.split.2x1")
                    }
                }
            }
            if let single, single.isPackage {
                Button { workspace.showPackageContents(single.url) } label: {
                    Label("Show Package Contents", systemImage: "shippingbox")
                }
            }

            if let single {
                let apps = Array(compatibleApps(for: single.url).prefix(14))
                Menu {
                    ForEach(apps) { app in
                        Button {
                            workspace.openWith(ids, appURL: app.url)
                        } label: {
                            Label {
                                Text(app.name)
                            } icon: {
                                Image(nsImage: app.menuIcon)
                            }
                        }
                    }
                    if !apps.isEmpty { Divider() }
                    Button { workspace.chooseAppAndOpen(ids) } label: {
                        Label("Choose Application...", systemImage: "ellipsis.circle")
                    }
                } label: {
                    Label("Open With", systemImage: "square.and.arrow.up.on.square")
                }
            }

            Button {
                pane.selection = ids
                workspace.toggleQuickLook()
            } label: {
                Label("Quick Look (Space)", systemImage: "eye")
            }
            Divider()
        }

        Group {
            if hasArchive {
                Button { workspace.extract(ids, intoSubfolder: false) } label: {
                    Label("Extract Here", systemImage: "tray.and.arrow.up")
                }
                Button { workspace.extract(ids, intoSubfolder: true) } label: {
                    Label("Extract to Subfolder", systemImage: "folder.badge.gearshape")
                }
            }
            Menu {
                Button { workspace.compress(ids, format: .zip) } label: { Label("Compress to .ZIP", systemImage: "doc.zipper") }
                Button { workspace.compress(ids, format: .tarGz) } label: { Label("Compress to .TAR.GZ", systemImage: "archivebox.fill") }
                Button { workspace.compress(ids, format: .tar) } label: { Label("Compress to .TAR", systemImage: "archivebox") }
            } label: {
                Label("Compress / Create Archive", systemImage: "doc.zipper")
            }
            Divider()
            Menu {
                ForEach(FinderTag.allCases) { tag in
                    Button {
                        workspace.toggleTag(tag, on: ids)
                    } label: {
                        Label {
                            Text(tag.rawValue)
                        } icon: {
                            Image(nsImage: tag.dotImage)
                        }
                    }
                }
                Divider()
                Button { workspace.clearTags(on: ids) } label: {
                    Label("Clear Tags", systemImage: "xmark.circle")
                }
            } label: {
                Label("Finder Color Tags", systemImage: "tag")
            }
            if hasFolder {
                Button { workspace.pin(ids) } label: {
                    Label("Pin to Quick access", systemImage: "pin")
                }
            }
            Divider()
        }

        Group {
            Button { workspace.copy(ids, cut: true) } label: { Label("Cut", systemImage: "scissors") }
            Button { workspace.copy(ids, cut: false) } label: { Label("Copy", systemImage: "doc.on.doc") }
            Button { workspace.duplicate(ids) } label: { Label("Duplicate", systemImage: "plus.rectangle.on.rectangle") }
            Button { workspace.makeSymlink(ids) } label: { Label("Create Shortcut (Symlink)", systemImage: "arrowshape.turn.up.left") }
            if workspace.showDualPane {
                Button { workspace.transferToOtherPane(ids, move: false) } label: { Label("Copy to Other Pane", systemImage: "arrow.right.doc.on.clipboard") }
                Button { workspace.transferToOtherPane(ids, move: true) } label: { Label("Move to Other Pane", systemImage: "arrow.right.square") }
            }
            Menu {
                Button { workspace.copyPaths(ids, shellEscaped: false) } label: { Label("Copy as Path", systemImage: "link") }
                Button { workspace.copyPaths(ids, shellEscaped: true) } label: { Label("Copy Terminal-Escaped Path", systemImage: "terminal") }
                Button { workspace.copyFilenames(ids) } label: { Label("Copy File Name", systemImage: "textformat") }
            } label: {
                Label("Copy Path / Name", systemImage: "link")
            }
            Divider()
        }

        Group {
            if let single {
                Button {
                    workspace.openTerminal(at: single.isFolder ? single.url : single.url.deletingLastPathComponent())
                } label: {
                    Label("Open Terminal Here", systemImage: "terminal")
                }
                Button { workspace.openInEditor(at: single.url) } label: {
                    Label("Open in Editor", systemImage: "chevron.left.forwardslash.chevron.right")
                }
            }
            Button { workspace.revealInFinder(ids) } label: {
                Label("Show in macOS Finder", systemImage: "macwindow")
            }
            Divider()
            if let single {
                Button { workspace.startRename(single.id) } label: {
                    Label("Rename (F2)", systemImage: "pencil")
                }
            } else {
                Button { workspace.batchRenameItems = items } label: {
                    Label("Batch Rename \(ids.count) Items...", systemImage: "character.cursor.ibeam")
                }
            }
            Button { workspace.trash(ids) } label: {
                Label("Move to Trash", systemImage: "trash")
            }
            Button(role: .destructive) { workspace.confirmPermanentDelete(ids) } label: {
                Label("Delete Permanently...", systemImage: "trash.slash")
            }
            Divider()
            Button { workspace.showProperties(ids) } label: {
                Label("Properties / Checksums / Permissions", systemImage: "info.circle")
            }
        }
    }
}

struct BackgroundContextMenu: View {
    @ObservedObject var workspace: WorkspaceModel
    @ObservedObject var pane: ExplorerPane

    var body: some View {
        Group {
            Menu {
                ForEach(ViewMode.allCases) { mode in
                    Button {
                        pane.viewMode = mode
                    } label: {
                        Label(mode.rawValue, systemImage: pane.viewMode == mode ? "checkmark" : mode.icon)
                    }
                }
            } label: {
                Label("View", systemImage: "eye")
            }

            Menu {
                Button("Name") {
                    pane.sortOrder = [KeyPathComparator(\FileItem.name, comparator: String.StandardComparator.localizedStandard)]
                }
                Button("Date modified") {
                    pane.sortOrder = [KeyPathComparator(\FileItem.modified, order: .reverse)]
                }
                Button("Type") {
                    pane.sortOrder = [KeyPathComparator(\FileItem.kind)]
                }
                Button("Size") {
                    pane.sortOrder = [KeyPathComparator(\FileItem.size, order: .reverse)]
                }
            } label: {
                Label("Sort by", systemImage: "arrow.up.arrow.down")
            }

            Menu {
                ForEach(GroupField.allCases) { grp in
                    Button(grp.rawValue) { pane.groupBy = grp }
                }
            } label: {
                Label("Group by", systemImage: "square.grid.3x1.below.line.grid.1x2")
            }

            Button { pane.reload() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            Divider()
        }

        Group {
            if pane.isRealDirectory {
                Button { workspace.newFolder(in: pane.current) } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                }
                Menu {
                    ForEach(NewFileTemplate.allCases) { tpl in
                        Button {
                            workspace.createNewFile(template: tpl, in: pane.current)
                        } label: {
                            Label(tpl.rawValue, systemImage: tpl.icon)
                        }
                    }
                    Divider()
                    Button {
                        workspace.customFileNameText = "untitled.txt"
                        workspace.showNewCustomFileAlert = true
                    } label: {
                        Label("Custom File...", systemImage: "doc.badge.plus")
                    }
                } label: {
                    Label("New File", systemImage: "doc.badge.plus")
                }
                Divider()
                Button { workspace.paste(into: pane.current) } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                }
                Button { workspace.paste(into: pane.current, forceMove: true) } label: {
                    Label("Paste (Move Items Here)", systemImage: "arrow.right.doc.on.clipboard")
                }
            }

            Divider()
            Button { pane.showHidden.toggle() } label: {
                Label(pane.showHidden ? "Hide Hidden Items" : "Show Hidden Items", systemImage: pane.showHidden ? "eye.slash" : "eye")
            }
            Button { workspace.openTerminal(at: pane.current) } label: {
                Label("Open Terminal Here", systemImage: "terminal")
            }
            Button { workspace.revealInFinder([]) } label: {
                Label("Show in macOS Finder", systemImage: "macwindow")
            }
            Divider()
            Button { workspace.showProperties([]) } label: {
                Label("Folder Properties", systemImage: "info.circle")
            }
        }
    }
}

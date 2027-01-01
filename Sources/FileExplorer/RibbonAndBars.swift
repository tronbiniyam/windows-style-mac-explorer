import AppKit
import SwiftUI

enum RibbonTab: String, CaseIterable {
    case home = "Home"
    case share = "Share & Zip"
    case view = "View"
    case tools = "Power Tools"

    var tabIcon: String {
        switch self {
        case .home: return "house"
        case .share: return "archivebox"
        case .view: return "eye"
        case .tools: return "wrench.and.screwdriver"
        }
    }
}

// MARK: - Top Windows 11 / Fluent Ribbon

struct RibbonView: View {
    @ObservedObject var workspace: WorkspaceModel
    @Binding var selectedTab: RibbonTab
    @Binding var isCollapsed: Bool
    var openNewWindow: () -> Void

    @State private var hoveredTab: RibbonTab?

    private var pane: ExplorerPane { workspace.activePane }
    private var selection: Set<String> { pane.selection }
    private var hasSelection: Bool { !selection.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            // Top Tab Strip
            HStack(spacing: 4) {
                fileMenuButton
                    .padding(.trailing, 4)

                ForEach(RibbonTab.allCases, id: \.self) { item in
                    let isSelected = (selectedTab == item && !isCollapsed)
                    let isHovered = (hoveredTab == item)
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            if selectedTab == item && isCollapsed {
                                isCollapsed = false
                            } else {
                                selectedTab = item
                                isCollapsed = false
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: item.tabIcon)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? windowsBlue : .secondary)
                            Text(item.rawValue)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.82))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    isSelected
                                        ? Color(nsColor: .controlBackgroundColor)
                                        : (isHovered ? Color.primary.opacity(0.05) : Color.clear)
                                )
                        )
                        .overlay(alignment: .bottom) {
                            if isSelected {
                                Capsule()
                                    .fill(fluentAccentGradient)
                                    .frame(height: 2.5)
                                    .padding(.horizontal, 10)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .onHover { inside in
                        hoveredTab = inside ? item : (hoveredTab == item ? nil : hoveredTab)
                    }
                }

                Spacer()

                if workspace.showDualPane {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(windowsBlue)
                            .frame(width: 6, height: 6)
                        Text(workspace.activePaneIsSecondary ? "Right Pane" : "Left Pane")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(windowsBlue)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(windowsBlue.opacity(0.12)))
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isCollapsed.toggle()
                    }
                } label: {
                    Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.primary.opacity(0.04))
                        )
                }
                .padding(.trailing, 8)
                .help(isCollapsed ? "Expand the ribbon" : "Minimize the ribbon")
            }
            .buttonStyle(.plain)
            .padding(.leading, 10)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial)

            if !isCollapsed {
                ScrollView(.horizontal, showsIndicators: false) {
                    Group {
                        switch selectedTab {
                        case .home: homeTab
                        case .share: shareTab
                        case .view: viewTab
                        case .tools: toolsTab
                        }
                    }
                    .frame(minHeight: 96, maxHeight: 96, alignment: .leading)
                    .padding(.horizontal, 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.92))
                .overlay(alignment: .top) { Divider().opacity(0.6) }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
            }
            Divider()
        }
    }

    private var fileMenuButton: some View {
        RibbonMenuButton {
            NativeMenus.makeFileRibbonMenu(workspace: workspace, openNewWindow: openNewWindow)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 10.5))
                Text("File")
                    .font(.system(size: 12, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .opacity(0.85)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(fluentAccentGradient)
                    .shadow(color: windowsBlue.opacity(0.28), radius: 3, y: 1)
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    // MARK: Home Ribbon Tab

    private var homeTab: some View {
        HStack(alignment: .top, spacing: 0) {
            RibbonGroup(title: "Clipboard") {
                RibbonButton(title: "Pin Quick\naccess", icon: "pin.fill", color: .orange, large: true) {
                    workspace.pin(selection)
                }
                RibbonButton(title: "Copy", icon: "doc.on.doc.fill", large: true) {
                    workspace.copy(selection, cut: false)
                }
                .disabled(!hasSelection)

                RibbonButton(title: "Paste", icon: "doc.on.clipboard.fill", color: .brown, large: true) {
                    workspace.paste()
                }
                .disabled(!pane.isRealDirectory)

                VStack(alignment: .leading, spacing: 3) {
                    RibbonButton(title: "Cut", icon: "scissors") { workspace.copy(selection, cut: true) }
                        .disabled(!hasSelection)
                    RibbonButton(title: "Move Here", icon: "arrow.right.doc.on.clipboard") {
                        workspace.paste(forceMove: true)
                    }
                    .disabled(!pane.isRealDirectory)
                    RibbonMenuButton {
                        NativeMenus.makeCopyPathMenu(for: selection, workspace: workspace)
                    } label: {
                        RibbonLabel(title: "Copy path", icon: "link", hasDropdown: true)
                    }
                }
            }

            RibbonGroup(title: "Organize") {
                RibbonButton(title: "Move\nto", icon: "arrowshape.turn.up.right.fill", large: true) {
                    workspace.transferWithDialog(selection, move: true)
                }
                .disabled(!hasSelection)

                RibbonButton(title: "Copy\nto", icon: "plus.square.on.square.fill", large: true) {
                    workspace.transferWithDialog(selection, move: false)
                }
                .disabled(!hasSelection)

                VStack(alignment: .leading, spacing: 3) {
                    RibbonButton(title: "Duplicate", icon: "plus.rectangle.on.rectangle") {
                        workspace.duplicate(selection)
                    }
                    RibbonButton(title: "Make Shortcut", icon: "arrowshape.turn.up.left") {
                        workspace.makeSymlink(selection)
                    }
                    RibbonButton(title: selection.count > 1 ? "Batch Rename" : "Rename (F2)", icon: "pencil") {
                        workspace.startRenameOrBatch()
                    }
                }
                .disabled(!hasSelection)

                RibbonMenuButton {
                    NativeMenus.makeDeleteMenu(for: selection, workspace: workspace)
                } label: {
                    RibbonLabel(title: "Delete", icon: "trash.fill", color: .red, large: true, hasDropdown: true)
                }
                .disabled(!hasSelection)
            }

            RibbonGroup(title: "New") {
                RibbonButton(title: "New\nfolder", icon: "folder.fill.badge.plus", color: Color(red: 0.95, green: 0.68, blue: 0.12), large: true) {
                    workspace.newFolder()
                }
                .disabled(!pane.isRealDirectory)

                RibbonMenuButton {
                    NativeMenus.makeNewFileMenu(in: pane.current, workspace: workspace)
                } label: {
                    RibbonLabel(title: "New\nitem", icon: "doc.badge.plus", color: windowsBlue, large: true, hasDropdown: true)
                }
                .disabled(!pane.isRealDirectory)

                RibbonButton(
                    title: "iPhone\nCopier",
                    icon: "iphone.and.arrow.forward",
                    color: windowsBlue,
                    large: true,
                    isActive: pane.isIPhoneCopier
                ) {
                    workspace.openIPhoneCopier()
                }
            }

            RibbonGroup(title: "Open & Tags") {
                RibbonButton(title: "Open", icon: "arrow.up.forward.app.fill", large: true) {
                    workspace.openSelected()
                }
                .disabled(!hasSelection)

                RibbonMenuButton {
                    NativeMenus.makeOpenWithMenu(for: selection, workspace: workspace)
                } label: {
                    RibbonLabel(title: "Open\nwith", icon: "square.and.arrow.up.on.square", large: true, hasDropdown: true)
                }
                .disabled(!hasSelection)

                RibbonMenuButton {
                    NativeMenus.makeFinderTagsMenu(for: selection, workspace: workspace)
                } label: {
                    RibbonLabel(title: "Finder\nTags", icon: "tag.fill", color: .purple, large: true, hasDropdown: true)
                }
                .disabled(!hasSelection)

                VStack(alignment: .leading, spacing: 3) {
                    RibbonButton(title: "Quick Look", icon: "eye") { workspace.toggleQuickLook() }
                        .disabled(!hasSelection)
                    RibbonButton(title: "Properties", icon: "info.circle") { workspace.showProperties() }
                    RibbonButton(title: "In Finder", icon: "macwindow") { workspace.revealInFinder(selection) }
                }
            }

            RibbonGroup(title: "History") {
                VStack(alignment: .leading, spacing: 3) {
                    RibbonButton(title: "Undo (⌘Z)", icon: "arrow.uturn.backward") {
                        workspace.undo()
                    }
                    .disabled(!workspace.undoJournal.canUndo)

                    RibbonButton(title: "Redo (⇧⌘Z)", icon: "arrow.uturn.forward") {
                        workspace.redo()
                    }
                    .disabled(!workspace.undoJournal.canRedo)

                    RibbonButton(title: "Journal (\(workspace.undoJournal.undoStack.count))", icon: "clock.arrow.circlepath") {
                        workspace.showOperationJournal = true
                    }
                }
            }

            RibbonGroup(title: "Select") {
                VStack(alignment: .leading, spacing: 3) {
                    RibbonButton(title: "Select all", icon: "checkmark.square") {
                        pane.selection = Set(pane.visible.map(\.id))
                    }
                    RibbonButton(title: "Select none", icon: "square") {
                        pane.selection = []
                    }
                    HStack(spacing: 6) {
                        RibbonButton(title: "Invert", icon: "arrow.triangle.2.circlepath") {
                            pane.selection = Set(pane.visible.map(\.id)).subtracting(pane.selection)
                        }
                        RibbonButton(title: "Pattern...", icon: "asterisk") {
                            workspace.showSelectPatternAlert = true
                        }
                    }
                }
            }
        }
    }

    private var openWithRibbonMenu: some View {
        let apps: [AppCandidate] = {
            guard let first = selection.first else { return [] }
            return Array(compatibleApps(for: URL(fileURLWithPath: first)).prefix(14))
        }()
        return Menu {
            if apps.isEmpty {
                Button { workspace.openSelected() } label: {
                    Label("Open with Default App", systemImage: "arrow.up.forward.app")
                }
            } else {
                ForEach(apps) { app in
                    Button {
                        workspace.openWith(selection, appURL: app.url)
                    } label: {
                        Label {
                            Text(app.name)
                        } icon: {
                            Image(nsImage: app.menuIcon)
                        }
                    }
                }
            }
            Divider()
            Button { workspace.chooseAppAndOpen(selection) } label: {
                Label("Choose Application...", systemImage: "ellipsis.circle")
            }
        } label: {
            RibbonLabel(title: "Open\nwith", icon: "square.and.arrow.up.on.square", large: true)
        }
    }

    // MARK: Share & Archive Ribbon Tab

    private var shareTab: some View {
        let urls = selection.sorted().map { URL(fileURLWithPath: $0) }
        let selectedItems = pane.items.filter { selection.contains($0.id) }
        let hasArchive = selectedItems.contains(where: \.isArchive)

        return HStack(alignment: .top, spacing: 0) {
            RibbonGroup(title: "Send") {
                ShareLink(items: urls) {
                    RibbonLabel(title: "Share /\nAirDrop", icon: "square.and.arrow.up", large: true)
                }
                .disabled(urls.isEmpty)

                RibbonButton(title: "Email", icon: "envelope.fill", large: true) {
                    NSSharingService(named: .composeEmail)?.perform(withItems: urls)
                }
                .disabled(urls.isEmpty)
            }

            RibbonGroup(title: "Compress (Create Archive)") {
                RibbonButton(title: "Create\n.ZIP", icon: "doc.zipper", color: .orange, large: true) {
                    workspace.compress(selection, format: .zip)
                }
                RibbonButton(title: "Create\n.TAR.GZ", icon: "archivebox.fill", color: .brown, large: true) {
                    workspace.compress(selection, format: .tarGz)
                }
                RibbonButton(title: "Create\n.TAR", icon: "archivebox", large: true) {
                    workspace.compress(selection, format: .tar)
                }
            }
            .disabled(!hasSelection || !pane.isRealDirectory)

            RibbonGroup(title: "Extract (Unzip / Untar)") {
                RibbonButton(title: "Extract\nHere", icon: "tray.and.arrow.up.fill", color: .green, large: true) {
                    workspace.extract(selection, intoSubfolder: false)
                }
                RibbonButton(title: "Extract to\nSubfolder", icon: "folder.fill.badge.gearshape", color: windowsBlue, large: true) {
                    workspace.extract(selection, intoSubfolder: true)
                }
            }
            .disabled(!hasArchive)
        }
    }

    // MARK: View Ribbon Tab

    private var viewTab: some View {
        HStack(alignment: .top, spacing: 0) {
            RibbonGroup(title: "Panes") {
                RibbonButton(title: "Navigation\npane", icon: "sidebar.left", large: true, isActive: workspace.showNavigationPane) {
                    workspace.showNavigationPane.toggle()
                }
                RibbonButton(title: "Preview\npane", icon: "sidebar.right", large: true, isActive: workspace.showPreviewPane) {
                    workspace.showPreviewPane.toggle()
                    if workspace.showPreviewPane { workspace.showDetailsPane = false }
                }
                RibbonButton(title: "Details\npane", icon: "info.square", large: true, isActive: workspace.showDetailsPane) {
                    workspace.showDetailsPane.toggle()
                    if workspace.showDetailsPane { workspace.showPreviewPane = false }
                }
                RibbonButton(title: "Dual-Pane\nSplit", icon: "rectangle.split.2x1", color: .purple, large: true, isActive: workspace.showDualPane) {
                    workspace.showDualPane.toggle()
                }
            }

            RibbonGroup(title: "Layout (Windows + Finder)") {
                ForEach(ViewMode.allCases) { mode in
                    RibbonButton(
                        title: mode.rawValue.replacingOccurrences(of: " ", with: "\n"),
                        icon: mode.icon,
                        large: true,
                        isActive: pane.viewMode == mode
                    ) {
                        pane.viewMode = mode
                    }
                }
            }

            RibbonGroup(title: "Current View") {
                RibbonMenuButton {
                    NativeMenus.makeSortByMenu(pane: pane)
                } label: {
                    RibbonLabel(title: "Sort\nby", icon: "arrow.up.arrow.down", large: true, hasDropdown: true)
                }

                RibbonMenuButton {
                    NativeMenus.makeGroupByMenu(pane: pane)
                } label: {
                    RibbonLabel(title: "Group\nby", icon: "square.grid.3x1.below.line.grid.1x2", large: true, hasDropdown: true)
                }
            }

            RibbonGroup(title: "Show / Hide") {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle("File name extensions", isOn: Binding(
                            get: { pane.showExtensions },
                            set: { pane.showExtensions = $0 }
                        ))
                        Toggle("Hidden items (⇧⌘.)", isOn: Binding(
                            get: { pane.showHidden },
                            set: { pane.showHidden = $0 }
                        ))
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle("Keep folders on top", isOn: Binding(
                            get: { pane.keepFoldersOnTop },
                            set: { pane.keepFoldersOnTop = $0 }
                        ))
                        Toggle("Item check boxes", isOn: Binding(
                            get: { pane.showCheckboxes },
                            set: { pane.showCheckboxes = $0 }
                        ))
                    }
                }
                .toggleStyle(.checkbox)
                .padding(.top, 4)
            }
        }
    }

    // MARK: Power Tools Ribbon Tab

    private var toolsTab: some View {
        let selectedItems = pane.items.filter { selection.contains($0.id) }
        let singlePackage = selectedItems.count == 1 && selectedItems.first?.isPackage == true

        return HStack(alignment: .top, spacing: 0) {
            RibbonGroup(title: "Developer & Shell") {
                RibbonButton(title: "Open\nTerminal", icon: "terminal.fill", color: .primary, large: true) {
                    workspace.openTerminal()
                }
                RibbonButton(title: "Open in\nEditor", icon: "chevron.left.forwardslash.chevron.right", color: windowsBlue, large: true) {
                    workspace.openInEditor()
                }
                RibbonButton(title: "Package\nContents", icon: "shippingbox.fill", color: .orange, large: true) {
                    if let pkg = selectedItems.first {
                        workspace.showPackageContents(pkg.url)
                    }
                }
                .disabled(!singlePackage)
            }

            RibbonGroup(title: "Dual-Pane Commander") {
                RibbonButton(title: workspace.showDualPane ? "Single\nPane" : "Dual\nPane", icon: "rectangle.split.2x1", color: .purple, large: true, isActive: workspace.showDualPane) {
                    workspace.showDualPane.toggle()
                }
                RibbonButton(title: "Copy →\nOther Pane", icon: "arrow.right.doc.on.clipboard", large: true) {
                    workspace.transferToOtherPane(selection, move: false)
                }
                .disabled(!workspace.showDualPane || !hasSelection)

                RibbonButton(title: "Move →\nOther Pane", icon: "arrow.right.square.fill", color: .orange, large: true) {
                    workspace.transferToOtherPane(selection, move: true)
                }
                .disabled(!workspace.showDualPane || !hasSelection)
            }

            RibbonGroup(title: "Transfers & Integrity") {
                RibbonButton(
                    title: "iPhone\nCopier",
                    icon: "iphone.and.arrow.forward",
                    color: windowsBlue,
                    large: true,
                    isActive: pane.isIPhoneCopier
                ) {
                    workspace.openIPhoneCopier()
                }

                RibbonButton(
                    title: "Transfer\nQueue",
                    icon: "arrow.left.arrow.right.square.fill",
                    color: windowsBlue,
                    large: true,
                    isActive: workspace.transferManager.showQueuePanel
                ) {
                    workspace.transferManager.showQueuePanel.toggle()
                }

                RibbonButton(
                    title: "Verified\nCopy",
                    icon: "checkmark.shield.fill",
                    color: .green,
                    large: true,
                    isActive: workspace.transferManager.verifiedCopyEnabled
                ) {
                    workspace.transferManager.verifiedCopyEnabled.toggle()
                }

                RibbonButton(
                    title: "Undo\nJournal",
                    icon: "clock.arrow.circlepath",
                    color: .orange,
                    large: true
                ) {
                    workspace.showOperationJournal = true
                }
            }

            RibbonGroup(title: "Batch & Security") {
                RibbonButton(title: "Batch\nRename", icon: "character.cursor.ibeam", large: true) {
                    let targets = selectedItems.isEmpty ? pane.visible : selectedItems
                    if !targets.isEmpty {
                        workspace.batchRenameItems = targets
                    }
                }
                .disabled(pane.visible.isEmpty)

                RibbonButton(title: "Checksums &\nPermissions", icon: "checkmark.shield.fill", color: .green, large: true) {
                    workspace.showProperties()
                }
            }

            RibbonGroup(title: "Search Filters") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Search All Subfolders (Recursive)", isOn: Binding(
                        get: { pane.deepSearch },
                        set: { pane.deepSearch = $0 }
                    ))
                    .toggleStyle(.checkbox)

                    HStack(spacing: 6) {
                        Text("Filter Type:")
                            .foregroundStyle(.secondary)
                        Picker("", selection: Binding(
                            get: { pane.kindFilter },
                            set: { pane.kindFilter = $0 }
                        )) {
                            ForEach(SearchKindFilter.allCases) { kind in
                                Text(kind.rawValue).tag(kind)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 140)
                    }
                }
                .padding(.top, 4)
            }
        }
    }
}

// MARK: - Fluent Ribbon Building Blocks (With Hover Cards & Active Glow)

struct RibbonGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 3) {
            HStack(alignment: .top, spacing: 5) { content }
                .frame(maxHeight: .infinity, alignment: .top)
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(.secondary.opacity(0.75))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: 1)
                .padding(.vertical, 10)
        }
    }
}

struct RibbonButton: View {
    let title: String
    let icon: String
    var color = windowsBlue
    var large = false
    var isActive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RibbonLabel(title: title, icon: icon, color: color, large: large, isActive: isActive)
        }
    }
}

struct RibbonLabel: View {
    let title: String
    let icon: String
    var color = windowsBlue
    var large = false
    var isActive = false
    var hasDropdown = false
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        let image = Image(systemName: icon)
            .foregroundStyle(isEnabled ? color : Color.secondary.opacity(0.45))

        Group {
            if large {
                VStack(spacing: 3) {
                    image
                        .font(.system(size: 19, weight: .medium))
                        .frame(height: 25)
                        .scaleEffect(isHovered && isEnabled ? 1.08 : 1.0)
                    HStack(spacing: 2) {
                        Text(title)
                            .font(.system(size: 10.5, weight: isActive ? .semibold : .regular))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                        if hasDropdown {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 7.5, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: true)
                }
                .frame(minWidth: 52)
                .padding(.horizontal, 5)
                .padding(.vertical, 4)
            } else {
                HStack(spacing: 5) {
                    image.font(.system(size: 11, weight: .medium)).frame(width: 14)
                    Text(title).font(.system(size: 11)).lineLimit(1)
                    if hasDropdown {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(
                    isActive
                        ? windowsBlue.opacity(0.16)
                        : (isHovered && isEnabled ? Color.primary.opacity(0.065) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(
                    isActive ? windowsBlue.opacity(0.45) : (isHovered && isEnabled ? Color.primary.opacity(0.09) : Color.clear),
                    lineWidth: 0.8
                )
        )
        .contentShape(Rectangle())
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = inside
            }
        }
    }
}

// MARK: - Sleek Windows 11 Tab Bar

struct PaneTabBar: View {
    @ObservedObject var pane: ExplorerPane
    let isActivePane: Bool
    let showActiveIndicator: Bool
    let onActivate: () -> Void

    @State private var hoveredTabID: UUID?
    @State private var plusHovered = false

    var body: some View {
        HStack(spacing: 4) {
            if showActiveIndicator {
                Circle()
                    .fill(isActivePane ? windowsBlue : Color.gray.opacity(0.35))
                    .frame(width: 7, height: 7)
                    .padding(.leading, 8)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(pane.tabs) { tab in
                        let selected = tab.id == pane.activeTabID
                        let hovered = hoveredTabID == tab.id
                        HStack(spacing: 7) {
                            FileIcon(url: tab.current, size: 14)
                            Text(tab.title)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Color.primary : Color.primary.opacity(0.78))
                                .lineLimit(1)
                                .frame(maxWidth: 145, alignment: .leading)

                            if pane.tabs.count > 1 {
                                Button {
                                    pane.closeTab(tab.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 16, height: 16)
                                        .background(Circle().fill(Color.primary.opacity(hovered ? 0.08 : 0)))
                                }
                                .buttonStyle(.plain)
                                .opacity(selected || hovered ? 1 : 0.45)
                            }
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5.5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(
                                    selected
                                        ? Color(nsColor: .textBackgroundColor)
                                        : (hovered ? Color.primary.opacity(0.05) : Color.clear)
                                )
                                .shadow(color: .black.opacity(selected ? 0.06 : 0), radius: 2, y: 1)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(selected ? Color.primary.opacity(0.12) : Color.clear, lineWidth: 0.8)
                        )
                        .overlay(alignment: .bottom) {
                            if selected {
                                Capsule()
                                    .fill(fluentAccentGradient)
                                    .frame(height: 2)
                                    .padding(.horizontal, 10)
                            }
                        }
                        .contentShape(Rectangle())
                        .onHover { inside in
                            hoveredTabID = inside ? tab.id : (hoveredTabID == tab.id ? nil : hoveredTabID)
                        }
                        .onTapGesture {
                            onActivate()
                            pane.selectTab(tab.id)
                        }
                        .contextMenu {
                            Button("New Tab") { pane.newTab() }
                            Button("Duplicate Tab") { pane.duplicateTab(tab.id) }
                            if pane.tabs.count > 1 {
                                Divider()
                                Button("Close Tab") { pane.closeTab(tab.id) }
                                Button("Close Other Tabs") { pane.closeOtherTabs(keeping: tab.id) }
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
                .padding(.leading, 6)
            }

            Button {
                onActivate()
                pane.newTab()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(plusHovered ? Color.primary.opacity(0.08) : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .onHover { plusHovered = $0 }
            .help("New Tab (⌘T)")

            Spacer(minLength: 4)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

// MARK: - Modern Pill Address & Search Row

struct NavCircleButton: View {
    let icon: String
    let disabled: Bool
    let helpText: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(disabled ? Color.secondary.opacity(0.35) : (isHovered ? windowsBlue : Color.primary.opacity(0.85)))
                .frame(width: 27, height: 27)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(!disabled && isHovered ? Color.primary.opacity(0.07) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

struct PaneAddressAndSearchRow: View {
    @ObservedObject var pane: ExplorerPane
    let onActivate: () -> Void
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                NavCircleButton(icon: "arrow.left", disabled: pane.back.isEmpty, helpText: "Back (⌘[)") {
                    onActivate(); pane.goBack()
                }
                NavCircleButton(icon: "arrow.right", disabled: pane.forward.isEmpty, helpText: "Forward (⌘])") {
                    onActivate(); pane.goForward()
                }
                NavCircleButton(icon: "arrow.up", disabled: pane.isThisPC, helpText: "Up one level (⌘↑)") {
                    onActivate(); pane.goUp()
                }
            }

            AddressBarView(pane: pane, onActivate: onActivate)

            // Modern Rounded Search Box
            HStack(spacing: 6) {
                Button {
                    onActivate()
                    pane.deepSearch.toggle()
                } label: {
                    Image(systemName: pane.deepSearch ? "arrow.triangle.branch" : "magnifyingglass")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(pane.deepSearch ? windowsBlue : .secondary)
                }
                .buttonStyle(.plain)
                .help(pane.deepSearch ? "Recursive subfolder search ON" : "Click to search subfolders recursively")

                TextField("Search \(displayName(pane.current))", text: $pane.search)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($searchFocused)
                    .onTapGesture { onActivate() }

                if pane.isSearching {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.6)
                } else if !pane.search.isEmpty {
                    Button {
                        pane.search = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Menu {
                    Toggle("Include Subfolders", isOn: $pane.deepSearch)
                    Divider()
                    ForEach(SearchKindFilter.allCases) { kind in
                        Button {
                            pane.kindFilter = kind
                        } label: {
                            HStack {
                                Text(kind.rawValue)
                                if pane.kindFilter == kind { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    Image(systemName: pane.kindFilter == .all ? "slider.horizontal.3" : "line.3.horizontal.decrease.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(pane.kindFilter == .all ? Color.secondary : windowsBlue)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Search filters")
            }
            .padding(.horizontal, 9)
            .frame(minWidth: 120, idealWidth: 210, maxWidth: 270)
            .frame(height: 29)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(searchFocused ? windowsBlue : Color.primary.opacity(0.14), lineWidth: searchFocused ? 1.5 : 0.9)
            )
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }
}

struct BreadcrumbChip: View {
    let title: String
    let isCurrent: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: isCurrent ? .semibold : .regular))
                .foregroundStyle(isCurrent ? Color.primary : Color.primary.opacity(0.78))
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isHovered ? windowsBlue.opacity(0.14) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

struct AddressBarView: View {
    @ObservedObject var pane: ExplorerPane
    let onActivate: () -> Void
    @State private var text = ""
    @FocusState private var editing: Bool

    var body: some View {
        HStack(spacing: 5) {
            Button {
                onActivate()
                pane.go(to: VirtualLocation.thisPCURL)
            } label: {
                FileIcon(url: pane.current, size: 15)
            }
            .buttonStyle(.plain)
            .padding(.leading, 2)
            .help("Go to This PC")

            ZStack(alignment: .leading) {
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(editing ? Color.primary : Color.clear)
                    .focused($editing)
                    .onChange(of: editing) { isEditing in
                        if isEditing {
                            onActivate()
                            text = pane.isRealDirectory ? pane.current.path : displayName(pane.current)
                        }
                    }
                    .onSubmit {
                        pane.openPathInput(text)
                        editing = false
                    }
                    .onExitCommand { editing = false }

                if !editing {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 1) {
                            if pane.isThisPC {
                                Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.secondary)
                                BreadcrumbChip(title: "This PC", isCurrent: true) {}
                            } else if pane.isIPhoneCopier {
                                BreadcrumbChip(title: "This PC", isCurrent: false) {
                                    onActivate()
                                    pane.go(to: VirtualLocation.thisPCURL)
                                }
                                Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.secondary)
                                BreadcrumbChip(title: "iPhone & Storage Copier", isCurrent: true) {}
                            } else if let tag = pane.activeTagFilter {
                                Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.secondary)
                                BreadcrumbChip(title: "Tag: \(tag.rawValue)", isCurrent: true) {}
                            } else {
                                BreadcrumbChip(title: "This PC", isCurrent: false) {
                                    onActivate()
                                    pane.go(to: VirtualLocation.thisPCURL)
                                }

                                let parts = pane.current.pathComponents
                                ForEach(parts.indices, id: \.self) { i in
                                    let url = URL(fileURLWithPath: NSString.path(withComponents: Array(parts[...i])))
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundStyle(.secondary.opacity(0.65))
                                    BreadcrumbChip(title: displayName(url), isCurrent: i == parts.count - 1) {
                                        onActivate()
                                        pane.go(to: url)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Button {
                onActivate()
                editing = true
            } label: {
                Image(systemName: "pencil.line")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(3)
            }
            .buttonStyle(.plain)
            .help("Type folder path directly")

            Button(action: { onActivate(); pane.reload() }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(3)
            }
            .buttonStyle(.plain)
            .help("Refresh (⌘R)")
        }
        .padding(.horizontal, 8)
        .frame(height: 29)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(editing ? windowsBlue : Color.primary.opacity(0.14), lineWidth: editing ? 1.5 : 0.9)
        )
    }
}

// MARK: - Modern Frosted Status Bar

struct ExplorerStatusBar: View {
    @ObservedObject var workspace: WorkspaceModel

    private var pane: ExplorerPane { workspace.activePane }

    private var freeSpaceText: String? {
        guard pane.isRealDirectory else { return nil }
        let vals = try? pane.current.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let avail = vals?.volumeAvailableCapacityForImportantUsage ?? Int64(vals?.volumeAvailableCapacity ?? 0)
        guard avail > 0 else { return nil }
        return "\(avail.formatted(.byteCount(style: .file))) free"
    }

    var body: some View {
        let selected = pane.items.filter { pane.selection.contains($0.id) }
        let bytes = selected.filter { !$0.isFolder }.map(\.size).reduce(0, +)

        HStack(spacing: 12) {
            if pane.isThisPC {
                Label("\(VolumeInfo.mountedVolumes().count) drives mounted", systemImage: "internaldrive")
            } else if pane.isIPhoneCopier {
                Label(
                    "\(itemCount(workspace.deviceCopier.filteredSourceItems.count)) in copier catalog",
                    systemImage: "iphone.and.arrow.forward"
                )
            } else {
                Label(itemCount(pane.visible.count), systemImage: "folder")

                if !selected.isEmpty {
                    HStack(spacing: 5) {
                        Text("\(itemCount(selected.count)) selected")
                        if bytes > 0 {
                            Text("(\(bytes.formatted(.byteCount(style: .file))))")
                        }
                    }
                    .foregroundStyle(windowsBlue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(windowsBlue.opacity(0.12)))
                }

                if pane.kindFilter != .all {
                    Text("Filter: \(pane.kindFilter.rawValue)")
                        .foregroundStyle(windowsBlue)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(windowsBlue.opacity(0.12)))
                }
            }

            if let op = workspace.operationStatus {
                Button {
                    workspace.transferManager.showQueuePanel = true
                    workspace.transferManager.isPanelMinimized = false
                } label: {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small).scaleEffect(0.6)
                        Text(op).foregroundStyle(windowsBlue)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(windowsBlue.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .help("Click to open Floating Transfer Queue")
            } else if !workspace.transferManager.jobs.isEmpty {
                Button {
                    workspace.transferManager.showQueuePanel.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.left.arrow.right.square")
                        Text("Transfers (\(workspace.transferManager.jobs.count))")
                    }
                    .foregroundStyle(workspace.transferManager.showQueuePanel ? windowsBlue : .secondary)
                }
                .buttonStyle(.plain)
            }

            if workspace.transferManager.verifiedCopyEnabled {
                HStack(spacing: 3) {
                    Image(systemName: "checkmark.shield.fill")
                    Text("SHA-256 Verify ON")
                }
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 7)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(Color.green.opacity(0.12)))
            }

            deviceCopierStatusPill

            Spacer()

            if let free = freeSpaceText {
                Label(free, systemImage: "externaldrive")
            }

            // Segmented Pill View Mode Switcher
            HStack(spacing: 2) {
                ForEach(ViewMode.allCases) { mode in
                    let active = pane.viewMode == mode
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            pane.viewMode = mode
                        }
                    } label: {
                        Image(systemName: mode.icon)
                            .font(.system(size: 11, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? .white : .secondary)
                            .frame(width: 24, height: 20)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(active ? AnyShapeStyle(fluentAccentGradient) : AnyShapeStyle(Color.clear))
                            )
                    }
                    .buttonStyle(.plain)
                    .help(mode.rawValue)
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
        }
        .font(.system(size: 11.5))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial)
    }

    @ViewBuilder
    private var deviceCopierStatusPill: some View {
        switch workspace.deviceCopier.runState {
        case .copying:
            let pct = workspace.deviceCopier.bytesTargetTotal > 0
                ? Int((Double(workspace.deviceCopier.bytesCopiedTotal) / Double(workspace.deviceCopier.bytesTargetTotal)) * 100)
                : 0
            Button {
                workspace.openIPhoneCopier()
            } label: {
                HStack(spacing: 5) {
                    ProgressView().controlSize(.small).scaleEffect(0.58)
                    Text(String(format: "Copier %d%% • %.1f MB/s", pct, workspace.deviceCopier.currentSpeedMBps))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(windowsBlue)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(windowsBlue.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .help("Click to open iPhone & Storage Copier")
        case .paused:
            Button {
                workspace.openIPhoneCopier()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "pause.circle.fill")
                    Text("Copier Paused — Resume")
                }
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(Color.orange.opacity(0.14)))
            }
            .buttonStyle(.plain)
        case .interrupted:
            Button {
                workspace.openIPhoneCopier()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text("Copier Interrupted — Resume Saved")
                }
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(Color.orange.opacity(0.14)))
            }
            .buttonStyle(.plain)
        default:
            EmptyView()
        }
    }
}

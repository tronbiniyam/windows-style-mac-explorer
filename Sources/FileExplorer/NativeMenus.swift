import AppKit
import SwiftUI

// MARK: - Closure-Backed NSMenuItem & SF Symbol Menu Helper

final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(
        title: String,
        symbol: String? = nil,
        customImage: NSImage? = nil,
        tintColor: NSColor? = nil,
        keyEquivalent: String = "",
        isChecked: Bool = false,
        isEnabled: Bool = true,
        handler: @escaping () -> Void
    ) {
        self.handler = handler
        super.init(title: title, action: #selector(invoke), keyEquivalent: keyEquivalent)
        self.target = self
        self.isEnabled = isEnabled
        if isChecked {
            self.state = .on
        }
        if let customImage {
            self.image = customImage
        } else if let symbol, let symImg = Self.makeSymbolImage(symbol, tint: tintColor) {
            self.image = symImg
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func invoke() {
        handler()
    }

    static func makeSymbolImage(_ name: String, tint: NSColor? = nil) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        if let tint {
            let size = base.size
            let colored = NSImage(size: size, flipped: false) { rect in
                base.draw(in: rect)
                tint.setFill()
                rect.fill(using: .sourceAtop)
                return true
            }
            colored.isTemplate = false
            return colored
        }
        base.isTemplate = true
        return base
    }
}

extension NSMenu {
    func addSubmenuItem(title: String, symbol: String? = nil, submenu: NSMenu, isEnabled: Bool = true) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = isEnabled
        if let symbol {
            item.image = ActionMenuItem.makeSymbolImage(symbol)
        }
        item.submenu = submenu
        addItem(item)
    }
}

// MARK: - Zero-Interference Right-Click Anchor & Window Event Monitor

final class RightClickAnchorNSView: NSView {
    var priority: Int = 1
    var onBeforePopup: (() -> Void)?
    var menuBuilder: (() -> NSMenu)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Never intercept left-clicks, double-clicks, hover, scroll, or drag-and-drop!
        nil
    }
}

struct RightClickAnchor: NSViewRepresentable {
    var priority: Int = 1
    var onBeforePopup: (() -> Void)? = nil
    let menuBuilder: () -> NSMenu

    func makeNSView(context: Context) -> RightClickAnchorNSView {
        let v = RightClickAnchorNSView(frame: .zero)
        v.priority = priority
        v.onBeforePopup = onBeforePopup
        v.menuBuilder = menuBuilder
        return v
    }

    func updateNSView(_ nsView: RightClickAnchorNSView, context: Context) {
        nsView.priority = priority
        nsView.onBeforePopup = onBeforePopup
        nsView.menuBuilder = menuBuilder
    }
}

final class RightClickEventMonitor {
    static let shared = RightClickEventMonitor()
    private var monitor: Any?

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            let isRightClick = event.type == .rightMouseDown ||
                (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            guard isRightClick,
                  let window = event.window,
                  let rootView = window.contentView else {
                return event
            }

            let ptInWindow = event.locationInWindow
            var matches: [(view: RightClickAnchorNSView, area: CGFloat)] = []
            Self.collectAnchors(in: rootView, pointInWindow: ptInWindow, into: &matches)

            guard let best = matches.sorted(by: { a, b in
                if a.view.priority != b.view.priority {
                    return a.view.priority > b.view.priority
                }
                return a.area < b.area
            }).first else {
                return event
            }

            best.view.onBeforePopup?()
            if let menu = best.view.menuBuilder?(), menu.items.count > 0 {
                NSMenu.popUpContextMenu(menu, with: event, for: best.view)
                return nil
            }
            return event
        }
    }

    private static func collectAnchors(
        in view: NSView,
        pointInWindow: NSPoint,
        into results: inout [(view: RightClickAnchorNSView, area: CGFloat)]
    ) {
        guard !view.isHidden, view.alphaValue > 0.01 else { return }
        let rectInWindow = view.convert(view.bounds, to: nil)
        // Skip clipped scrollview branches when point isn't inside clipView
        if view is NSClipView && !rectInWindow.contains(pointInWindow) {
            return
        }
        if let anchor = view as? RightClickAnchorNSView,
           rectInWindow.width > 0, rectInWindow.height > 0,
           rectInWindow.contains(pointInWindow) {
            results.append((anchor, rectInWindow.width * rectInWindow.height))
        }
        for sub in view.subviews {
            collectAnchors(in: sub, pointInWindow: pointInWindow, into: &results)
        }
    }
}

// MARK: - Ribbon Popup Anchor (Lets Any Styled SwiftUI Button Pop a Native NSMenu Below Itself)

final class PopupAnchorNSView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct PopupAnchorRepresentable: NSViewRepresentable {
    let onReady: (PopupAnchorNSView) -> Void

    func makeNSView(context: Context) -> PopupAnchorNSView {
        let v = PopupAnchorNSView(frame: .zero)
        DispatchQueue.main.async { onReady(v) }
        return v
    }

    func updateNSView(_ nsView: PopupAnchorNSView, context: Context) {
        DispatchQueue.main.async { onReady(nsView) }
    }
}

struct RibbonMenuButton<LabelView: View>: View {
    let menuBuilder: () -> NSMenu
    @ViewBuilder let label: () -> LabelView
    @State private var anchorView: PopupAnchorNSView?

    var body: some View {
        Button {
            let menu = menuBuilder()
            if let anchor = anchorView, anchor.window != nil {
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: anchor)
            } else if let event = NSApp.currentEvent, let view = event.window?.contentView {
                NSMenu.popUpContextMenu(menu, with: event, for: view)
            }
        } label: {
            label()
                .background(PopupAnchorRepresentable { anchorView = $0 })
        }
    }
}

// MARK: - Native Menu Factories (Full-Color App Icons, Tag Dots & Action Icons!)

enum NativeMenus {
    static func makeOpenWithMenu(for ids: Set<String>, workspace: WorkspaceModel) -> NSMenu {
        let menu = NSMenu(title: "Open With")
        menu.autoenablesItems = false

        if let first = ids.sorted().first {
            let apps = compatibleApps(for: URL(fileURLWithPath: first))
            if apps.isEmpty {
                menu.addItem(ActionMenuItem(title: "Open with Default Application", symbol: "arrow.up.forward.app") {
                    workspace.open(ids)
                })
            } else {
                for app in apps.prefix(16) {
                    menu.addItem(ActionMenuItem(
                        title: app.name,
                        customImage: app.menuIcon
                    ) {
                        workspace.openWith(ids, appURL: app.url)
                    })
                }
            }
        }

        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Choose Application...", symbol: "ellipsis.circle") {
            workspace.chooseAppAndOpen(ids)
        })
        return menu
    }

    static func makeFinderTagsMenu(for ids: Set<String>, workspace: WorkspaceModel) -> NSMenu {
        let menu = NSMenu(title: "Finder Color Tags")
        menu.autoenablesItems = false

        let existingTags: Set<FinderTag> = {
            guard let first = ids.first else { return [] }
            return Set(FileItem(URL(fileURLWithPath: first)).tags)
        }()

        for tag in FinderTag.allCases {
            menu.addItem(ActionMenuItem(
                title: tag.rawValue,
                customImage: tag.dotImage,
                isChecked: existingTags.contains(tag)
            ) {
                workspace.toggleTag(tag, on: ids)
            })
        }
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Clear All Tags", symbol: "xmark.circle") {
            workspace.clearTags(on: ids)
        })
        return menu
    }

    static func makeNewFileMenu(in folder: URL?, workspace: WorkspaceModel) -> NSMenu {
        let menu = NSMenu(title: "New File")
        menu.autoenablesItems = false

        for tpl in NewFileTemplate.allCases {
            menu.addItem(ActionMenuItem(title: tpl.rawValue, symbol: tpl.icon) {
                workspace.createNewFile(template: tpl, in: folder)
            })
        }
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Custom File Name...", symbol: "doc.badge.plus") {
            workspace.customFileNameText = "untitled.txt"
            workspace.showNewCustomFileAlert = true
        })
        return menu
    }

    static func makeCompressMenu(for ids: Set<String>, workspace: WorkspaceModel) -> NSMenu {
        let menu = NSMenu(title: "Compress")
        menu.autoenablesItems = false
        menu.addItem(ActionMenuItem(title: "Compress to .ZIP", symbol: "doc.zipper", tintColor: .systemOrange) {
            workspace.compress(ids, format: .zip)
        })
        menu.addItem(ActionMenuItem(title: "Compress to .TAR.GZ", symbol: "archivebox.fill", tintColor: .systemBrown) {
            workspace.compress(ids, format: .tarGz)
        })
        menu.addItem(ActionMenuItem(title: "Compress to .TAR", symbol: "archivebox") {
            workspace.compress(ids, format: .tar)
        })
        return menu
    }

    static func makeCopyPathMenu(for ids: Set<String>, workspace: WorkspaceModel) -> NSMenu {
        let menu = NSMenu(title: "Copy Path")
        menu.autoenablesItems = false
        menu.addItem(ActionMenuItem(title: "Copy Full POSIX Path", symbol: "link") {
            workspace.copyPaths(ids, shellEscaped: false)
        })
        menu.addItem(ActionMenuItem(title: "Copy Terminal-Escaped Path", symbol: "terminal") {
            workspace.copyPaths(ids, shellEscaped: true)
        })
        if !ids.isEmpty {
            menu.addItem(ActionMenuItem(title: "Copy File Name Only", symbol: "textformat") {
                workspace.copyFilenames(ids)
            })
        }
        return menu
    }

    static func makeDeleteMenu(for ids: Set<String>, workspace: WorkspaceModel) -> NSMenu {
        let menu = NSMenu(title: "Delete")
        menu.autoenablesItems = false
        menu.addItem(ActionMenuItem(title: "Move to Trash (Delete)", symbol: "trash") {
            workspace.trash(ids)
        })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Delete Permanently...", symbol: "trash.slash", tintColor: .systemRed) {
            workspace.confirmPermanentDelete(ids)
        })
        return menu
    }

    static func makeSortByMenu(pane: ExplorerPane) -> NSMenu {
        let menu = NSMenu(title: "Sort by")
        menu.autoenablesItems = false
        menu.addItem(ActionMenuItem(title: "Name (A → Z)", symbol: "textformat.abc") {
            pane.sortOrder = [KeyPathComparator(\FileItem.name, comparator: String.StandardComparator.localizedStandard, order: .forward)]
        })
        menu.addItem(ActionMenuItem(title: "Name (Z → A)", symbol: "textformat.abc") {
            pane.sortOrder = [KeyPathComparator(\FileItem.name, comparator: String.StandardComparator.localizedStandard, order: .reverse)]
        })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Date Modified (Newest)", symbol: "calendar") {
            pane.sortOrder = [KeyPathComparator(\FileItem.modified, order: .reverse)]
        })
        menu.addItem(ActionMenuItem(title: "Date Modified (Oldest)", symbol: "calendar") {
            pane.sortOrder = [KeyPathComparator(\FileItem.modified, order: .forward)]
        })
        menu.addItem(ActionMenuItem(title: "Date Created (Newest)", symbol: "clock") {
            pane.sortOrder = [KeyPathComparator(\FileItem.created, order: .reverse)]
        })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Size (Largest)", symbol: "internaldrive") {
            pane.sortOrder = [KeyPathComparator(\FileItem.size, order: .reverse)]
        })
        menu.addItem(ActionMenuItem(title: "Size (Smallest)", symbol: "internaldrive") {
            pane.sortOrder = [KeyPathComparator(\FileItem.size, order: .forward)]
        })
        menu.addItem(ActionMenuItem(title: "Type", symbol: "doc") {
            pane.sortOrder = [KeyPathComparator(\FileItem.kind, order: .forward)]
        })
        return menu
    }

    static func makeGroupByMenu(pane: ExplorerPane) -> NSMenu {
        let menu = NSMenu(title: "Group by")
        menu.autoenablesItems = false
        for grp in GroupField.allCases {
            menu.addItem(ActionMenuItem(
                title: grp.rawValue,
                symbol: "square.grid.3x1.below.line.grid.1x2",
                isChecked: pane.groupBy == grp
            ) {
                pane.groupBy = grp
            })
        }
        return menu
    }

    static func makeFileRibbonMenu(workspace: WorkspaceModel, openNewWindow: @escaping () -> Void) -> NSMenu {
        let pane = workspace.activePane
        let menu = NSMenu(title: "File")
        menu.autoenablesItems = false
        menu.addItem(ActionMenuItem(title: "New Tab (⌘T)", symbol: "plus.square.on.square") { pane.newTab() })
        menu.addItem(ActionMenuItem(title: "New Window (⌘N)", symbol: "macwindow.badge.plus") { openNewWindow() })
        menu.addItem(ActionMenuItem(
            title: workspace.showDualPane ? "Close Dual-Pane Split (⌘D)" : "Open Dual-Pane Split (⌘D)",
            symbol: "rectangle.split.2x1"
        ) {
            workspace.showDualPane.toggle()
        })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Go to Folder... (⇧⌘G)", symbol: "folder") {
            workspace.goToFolderText = pane.isRealDirectory ? pane.current.path : "~"
            workspace.showGoToFolderAlert = true
        })
        menu.addItem(ActionMenuItem(title: "Open \"This PC\" Overview", symbol: "desktopcomputer") {
            pane.go(to: VirtualLocation.thisPCURL)
        })
        menu.addItem(ActionMenuItem(title: "iPhone & Storage Resumable Copier (⇧⌘I)", symbol: "iphone.and.arrow.forward", tintColor: .systemBlue) {
            workspace.openIPhoneCopier()
        })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Open Terminal Here", symbol: "terminal") { workspace.openTerminal() })
        menu.addItem(ActionMenuItem(title: "Open in Code / Text Editor", symbol: "chevron.left.forwardslash.chevron.right") { workspace.openInEditor() })
        menu.addItem(ActionMenuItem(title: "Show in macOS Finder", symbol: "macwindow") { workspace.revealInFinder(pane.selection) })
        menu.addItem(.separator())
        if pane.tabs.count > 1 {
            menu.addItem(ActionMenuItem(title: "Close Active Tab (⌘W)", symbol: "xmark.square") { pane.closeTab(pane.activeTabID) })
        }
        menu.addItem(ActionMenuItem(title: "Close Window", symbol: "xmark.circle") { NSApp.keyWindow?.performClose(nil) })
        return menu
    }

    // Full Item Right-Click Context Menu
    static func makeItemContextMenu(ids: Set<String>, workspace: WorkspaceModel, pane: ExplorerPane) -> NSMenu {
        let menu = NSMenu(title: "Item")
        menu.autoenablesItems = false

        let items = ids.sorted().map { id in
            pane.items.first(where: { $0.id == id }) ?? FileItem(URL(fileURLWithPath: id))
        }
        let single = items.count == 1 ? items.first : nil
        let hasFolder = items.contains(where: \.isFolder)
        let hasArchive = items.contains(where: \.isArchive)

        menu.addItem(ActionMenuItem(title: "Open", symbol: "arrow.up.forward.app") {
            workspace.open(ids, in: pane)
        })
        if let single, single.isFolder {
            menu.addItem(ActionMenuItem(title: "Open in New Tab", symbol: "plus.square.on.square") {
                pane.newTab(at: single.url)
            })
            if workspace.showDualPane {
                menu.addItem(ActionMenuItem(title: "Open in Other Pane", symbol: "rectangle.split.2x1") {
                    workspace.inactivePane.go(to: single.url)
                })
            }
        }
        if let single, single.isPackage {
            menu.addItem(ActionMenuItem(title: "Show Package Contents", symbol: "shippingbox") {
                workspace.showPackageContents(single.url)
            })
        }

        if single != nil {
            menu.addSubmenuItem(
                title: "Open With",
                symbol: "square.and.arrow.up.on.square",
                submenu: makeOpenWithMenu(for: ids, workspace: workspace)
            )
        }

        menu.addItem(ActionMenuItem(title: "Quick Look (Space)", symbol: "eye") {
            pane.selection = ids
            workspace.toggleQuickLook()
        })

        menu.addItem(.separator())

        if hasArchive {
            menu.addItem(ActionMenuItem(title: "Extract Here", symbol: "tray.and.arrow.up", tintColor: .systemGreen) {
                workspace.extract(ids, intoSubfolder: false)
            })
            menu.addItem(ActionMenuItem(title: "Extract to Subfolder", symbol: "folder.fill.badge.gearshape", tintColor: .systemBlue) {
                workspace.extract(ids, intoSubfolder: true)
            })
        }
        menu.addSubmenuItem(
            title: "Compress / Create Archive",
            symbol: "doc.zipper",
            submenu: makeCompressMenu(for: ids, workspace: workspace)
        )

        menu.addItem(.separator())

        menu.addSubmenuItem(
            title: "Finder Color Tags",
            symbol: "tag.fill",
            submenu: makeFinderTagsMenu(for: ids, workspace: workspace)
        )
        if hasFolder {
            menu.addItem(ActionMenuItem(title: "Pin to Quick access", symbol: "pin.fill", tintColor: .systemOrange) {
                workspace.pin(ids)
            })
        }

        menu.addItem(.separator())

        menu.addItem(ActionMenuItem(title: "Cut", symbol: "scissors") {
            workspace.copy(ids, cut: true)
        })
        menu.addItem(ActionMenuItem(title: "Copy", symbol: "doc.on.doc") {
            workspace.copy(ids, cut: false)
        })
        menu.addItem(ActionMenuItem(title: "Duplicate", symbol: "plus.rectangle.on.rectangle") {
            workspace.duplicate(ids)
        })
        menu.addItem(ActionMenuItem(title: "Create Shortcut (Symlink)", symbol: "arrowshape.turn.up.left") {
            workspace.makeSymlink(ids)
        })
        if workspace.showDualPane {
            menu.addItem(ActionMenuItem(title: "Copy to Other Pane", symbol: "arrow.right.doc.on.clipboard") {
                workspace.transferToOtherPane(ids, move: false)
            })
            menu.addItem(ActionMenuItem(title: "Move to Other Pane", symbol: "arrow.right.square") {
                workspace.transferToOtherPane(ids, move: true)
            })
        }
        menu.addSubmenuItem(
            title: "Copy Path / Name",
            symbol: "link",
            submenu: makeCopyPathMenu(for: ids, workspace: workspace)
        )

        menu.addItem(.separator())

        if let single {
            menu.addItem(ActionMenuItem(title: "Open Terminal Here", symbol: "terminal") {
                workspace.openTerminal(at: single.isFolder ? single.url : single.url.deletingLastPathComponent())
            })
            menu.addItem(ActionMenuItem(title: "Open in Editor", symbol: "chevron.left.forwardslash.chevron.right") {
                workspace.openInEditor(at: single.url)
            })
        }
        menu.addItem(ActionMenuItem(title: "Show in macOS Finder", symbol: "macwindow") {
            workspace.revealInFinder(ids)
        })

        menu.addItem(.separator())

        if let single {
            menu.addItem(ActionMenuItem(title: "Rename (F2)", symbol: "pencil") {
                workspace.startRename(single.id)
            })
        } else {
            menu.addItem(ActionMenuItem(title: "Batch Rename \(ids.count) Items...", symbol: "character.cursor.ibeam") {
                workspace.batchRenameItems = items
            })
        }
        menu.addItem(ActionMenuItem(title: "Move to Trash", symbol: "trash") {
            workspace.trash(ids)
        })
        menu.addItem(ActionMenuItem(title: "Delete Permanently...", symbol: "trash.slash", tintColor: .systemRed) {
            workspace.confirmPermanentDelete(ids)
        })

        menu.addItem(.separator())

        menu.addItem(ActionMenuItem(title: "Properties / Checksums / Permissions", symbol: "info.circle") {
            workspace.showProperties(ids)
        })
        return menu
    }

    // Empty Background Right-Click Context Menu
    static func makeBackgroundContextMenu(workspace: WorkspaceModel, pane: ExplorerPane) -> NSMenu {
        let menu = NSMenu(title: "Folder")
        menu.autoenablesItems = false

        let viewSub = NSMenu(title: "View")
        for mode in ViewMode.allCases {
            viewSub.addItem(ActionMenuItem(
                title: mode.rawValue,
                symbol: mode.icon,
                isChecked: pane.viewMode == mode
            ) {
                pane.viewMode = mode
            })
        }
        menu.addSubmenuItem(title: "View", symbol: "eye", submenu: viewSub)
        menu.addSubmenuItem(title: "Sort by", symbol: "arrow.up.arrow.down", submenu: makeSortByMenu(pane: pane))
        menu.addSubmenuItem(title: "Group by", symbol: "square.grid.3x1.below.line.grid.1x2", submenu: makeGroupByMenu(pane: pane))
        menu.addItem(ActionMenuItem(title: "Refresh", symbol: "arrow.clockwise") { pane.reload() })

        menu.addItem(.separator())

        if pane.isRealDirectory {
            menu.addItem(ActionMenuItem(title: "New Folder", symbol: "folder.fill.badge.plus", tintColor: .systemOrange) {
                workspace.newFolder(in: pane.current)
            })
            menu.addSubmenuItem(
                title: "New File",
                symbol: "doc.badge.plus",
                submenu: makeNewFileMenu(in: pane.current, workspace: workspace)
            )
            menu.addItem(.separator())
            menu.addItem(ActionMenuItem(title: "Paste", symbol: "doc.on.clipboard") {
                workspace.paste(into: pane.current)
            })
            menu.addItem(ActionMenuItem(title: "Paste (Move Items Here)", symbol: "arrow.right.doc.on.clipboard") {
                workspace.paste(into: pane.current, forceMove: true)
            })
            menu.addItem(.separator())
        }

        menu.addItem(ActionMenuItem(
            title: pane.showHidden ? "Hide Hidden Items" : "Show Hidden Items",
            symbol: pane.showHidden ? "eye.slash" : "eye"
        ) {
            pane.showHidden.toggle()
        })
        menu.addItem(ActionMenuItem(title: "Open Terminal Here", symbol: "terminal") {
            workspace.openTerminal(at: pane.current)
        })
        menu.addItem(ActionMenuItem(title: "Show in macOS Finder", symbol: "macwindow") {
            workspace.revealInFinder([])
        })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Folder Properties", symbol: "info.circle") {
            workspace.showProperties([])
        })
        return menu
    }

    // Sidebar Folder Tree Node Right-Click Menu
    static func makeSidebarFolderMenu(node: FolderTreeNode, workspace: WorkspaceModel) -> NSMenu {
        let menu = NSMenu(title: node.title)
        menu.autoenablesItems = false
        menu.addItem(ActionMenuItem(title: "Open", symbol: "folder") {
            workspace.activePane.go(to: node.url)
        })
        menu.addItem(ActionMenuItem(title: "Open in New Tab", symbol: "plus.square.on.square") {
            workspace.activePane.newTab(at: node.url)
        })
        if workspace.showDualPane {
            menu.addItem(ActionMenuItem(title: "Open in Other Pane", symbol: "rectangle.split.2x1") {
                workspace.inactivePane.go(to: node.url)
            })
        }
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "New Subfolder", symbol: "folder.fill.badge.plus", tintColor: .systemOrange) {
            workspace.newFolder(in: node.url)
            node.loadChildrenIfNeeded(force: true, showHidden: workspace.activePane.showHidden)
            node.isExpanded = true
        })
        menu.addItem(ActionMenuItem(title: "Pin to Quick access", symbol: "pin.fill", tintColor: .systemOrange) {
            workspace.pin([node.url.path])
        })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Open Terminal Here", symbol: "terminal") {
            workspace.openTerminal(at: node.url)
        })
        menu.addItem(ActionMenuItem(title: "Copy Path", symbol: "link") {
            workspace.copyPaths([node.url.path])
        })
        menu.addItem(ActionMenuItem(title: "Show in macOS Finder", symbol: "macwindow") {
            workspace.revealInFinder([node.url.path])
        })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Properties", symbol: "info.circle") {
            workspace.showProperties([node.url.path])
        })
        return menu
    }
}

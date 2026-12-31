import AppKit
import Quartz
import SwiftUI

// MARK: - Right-Hand Quick Look Preview & Details Panes

struct PreviewPaneView: NSViewRepresentable {
    let url: URL?

    func makeNSView(context: Context) -> QLPreviewView {
        QLPreviewView(frame: .zero, style: .normal)
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        if view.previewItem?.previewItemURL != url {
            view.previewItem = url as NSURL?
        }
    }
}

struct DetailsInspectorPaneView: View {
    @ObservedObject var workspace: WorkspaceModel

    private var activeItem: FileItem? {
        let pane = workspace.activePane
        if let first = pane.selection.first {
            return pane.items.first(where: { $0.id == first }) ?? FileItem(URL(fileURLWithPath: first))
        }
        return pane.isRealDirectory ? FileItem(pane.current) : nil
    }

    var body: some View {
        ScrollView {
            if let item = activeItem {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Spacer()
                        FileThumbnailView(item: item, size: 96)
                        Spacer()
                    }
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
                    )

                    Text(item.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .textSelection(.enabled)

                    Text(item.kind)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    Divider()

                    VStack(alignment: .leading, spacing: 7) {
                        detailRow("Location", item.url.deletingLastPathComponent().path)
                        if !item.isFolder {
                            detailRow("Size", "\(item.size.formatted(.byteCount(style: .file))) (\(item.size) bytes)")
                        }
                        detailRow("Modified", item.modified.formatted(date: .abbreviated, time: .shortened))
                        detailRow("Created", item.created.formatted(date: .abbreviated, time: .shortened))
                        detailRow("Permissions", "\(item.permissionsString) (\(item.octalPermissions))")
                        if item.isLocked {
                            detailRow("Status", "Locked (Immutable)")
                        }
                    }

                    Divider()

                    Text("Finder Tags")
                        .font(.system(size: 11.5, weight: .semibold))

                    HStack(spacing: 8) {
                        ForEach(FinderTag.allCases) { tag in
                            let active = item.tags.contains(tag)
                            Button {
                                workspace.toggleTag(tag, on: [item.id])
                            } label: {
                                Circle()
                                    .fill(tag.color)
                                    .frame(width: 16, height: 16)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.primary, lineWidth: active ? 2 : 0)
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(tag.rawValue)
                        }
                    }

                    Divider()

                    HStack(spacing: 8) {
                        Button("Properties...") {
                            workspace.showProperties([item.id])
                        }
                        Button("Copy Path") {
                            workspace.copyPaths([item.id])
                        }
                    }
                    .font(.system(size: 11.5))
                }
                .padding(14)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("Select an item to view details")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 60)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11.5))
                .textSelection(.enabled)
                .lineLimit(2)
        }
    }
}

// MARK: - Full Properties / Get Info Sheet (General + Permissions + Checksums + Tags)

struct PropertiesInspectorSheet: View {
    let item: FileItem
    @ObservedObject var workspace: WorkspaceModel
    @Environment(\.dismiss) private var dismiss

    enum Tab: String, CaseIterable {
        case general = "General"
        case permissions = "Security & Permissions"
        case checksums = "Checksums"
    }

    @State private var tab: Tab = .general
    @State private var folderCalculatedSize: Int64?
    @State private var calculatingSize = false

    // Permissions state
    @State private var modeBits: Int = 0o644
    @State private var lockedFlag: Bool = false

    // Checksums state
    @State private var checksums: FileChecksums?
    @State private var computingHash = false
    @State private var hashError: String?
    @State private var verifyHashInput: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(spacing: 12) {
                FileThumbnailView(item: item, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    Text(item.kind)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Picker("", selection: $tab) {
                Text("General").tag(Tab.general)
                Text("Permissions").tag(Tab.permissions)
                if !item.isFolder {
                    Text("Checksums").tag(Tab.checksums)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Divider()

            Group {
                switch tab {
                case .general:
                    generalSection
                case .permissions:
                    permissionsSection
                case .checksums:
                    checksumsSection
                }
            }
            .frame(minHeight: 230, alignment: .topLeading)

            Divider()

            HStack {
                Button("Show in Finder") {
                    workspace.revealInFinder([item.id])
                }
                Button("Copy Path") {
                    workspace.copyPaths([item.id])
                }
                Spacer()
                if tab == .permissions {
                    Button("Apply Permissions") {
                        workspace.updatePermissions(for: item.url, posixMode: modeBits, isLocked: lockedFlag)
                    }
                }
                Button("OK") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
        .onAppear {
            modeBits = item.posixPermissions & 0o777
            lockedFlag = item.isLocked
            if item.isFolder {
                calculatingSize = true
                let url = item.url
                Task.detached(priority: .utility) {
                    let total = calculateDirectorySize(at: url)
                    await MainActor.run {
                        folderCalculatedSize = total
                        calculatingSize = false
                    }
                }
            }
        }
    }

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Form {
                LabeledContent("Type:", value: item.kind)
                LabeledContent("Location:", value: item.url.deletingLastPathComponent().path)
                if item.isFolder {
                    LabeledContent("Total Size:") {
                        if calculatingSize {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small).scaleEffect(0.65)
                                Text("Calculating...")
                            }
                        } else if let total = folderCalculatedSize {
                            Text("\(total.formatted(.byteCount(style: .file))) (\(total) bytes)")
                        } else {
                            Text("—")
                        }
                    }
                } else {
                    LabeledContent("Size:", value: "\(item.size.formatted(.byteCount(style: .file))) (\(item.size) bytes)")
                }
                LabeledContent("Created:", value: item.created.formatted(date: .long, time: .shortened))
                LabeledContent("Modified:", value: item.modified.formatted(date: .long, time: .shortened))
                if item.isSymlink, let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: item.url.path) {
                    LabeledContent("Target:", value: dest)
                }
            }
            .textSelection(.enabled)

            Divider()

            HStack(spacing: 10) {
                Text("Finder Tags:")
                    .font(.system(size: 12, weight: .medium))
                ForEach(FinderTag.allCases) { tag in
                    let hasTag = item.tags.contains(tag)
                    Button {
                        workspace.toggleTag(tag, on: [item.id])
                        workspace.propertiesItem = FileItem(item.url)
                    } label: {
                        Circle()
                            .fill(tag.color)
                            .frame(width: 16, height: 16)
                            .overlay(Circle().strokeBorder(Color.primary, lineWidth: hasTag ? 2 : 0))
                    }
                    .buttonStyle(.plain)
                    .help(tag.rawValue)
                }
                if !item.tags.isEmpty {
                    Button("Clear") {
                        workspace.clearTags(on: [item.id])
                        workspace.propertiesItem = FileItem(item.url)
                    }
                    .font(.system(size: 11))
                }
            }
        }
    }

    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("POSIX Mode:")
                    .font(.system(size: 12, weight: .semibold))
                Text(String(format: "0%03o", modeBits))
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(windowsBlue)
                Spacer()
                Toggle("Locked (Immutable / Prevent Deletion)", isOn: $lockedFlag)
                    .toggleStyle(.checkbox)
            }

            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 10) {
                GridRow {
                    Text("Scope").fontWeight(.semibold)
                    Text("Read (r)").fontWeight(.semibold)
                    Text("Write (w)").fontWeight(.semibold)
                    Text("Execute (x)").fontWeight(.semibold)
                }
                Divider()
                permissionGridRow(label: "Owner (User)", rMask: 0o400, wMask: 0o200, xMask: 0o100)
                permissionGridRow(label: "Group", rMask: 0o040, wMask: 0o020, xMask: 0o010)
                permissionGridRow(label: "Everyone", rMask: 0o004, wMask: 0o002, xMask: 0o001)
            }
            .font(.system(size: 12))

            HStack(spacing: 8) {
                Text("Presets:")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Button("644 (Standard File)") { modeBits = 0o644 }
                Button("755 (Executable / Folder)") { modeBits = 0o755 }
                Button("600 (Private)") { modeBits = 0o600 }
            }
            .font(.system(size: 11))
        }
    }

    @ViewBuilder
    private func permissionGridRow(label: String, rMask: Int, wMask: Int, xMask: Int) -> some View {
        GridRow {
            Text(label)
            Toggle("", isOn: bitBinding(rMask)).labelsHidden().toggleStyle(.checkbox)
            Toggle("", isOn: bitBinding(wMask)).labelsHidden().toggleStyle(.checkbox)
            Toggle("", isOn: bitBinding(xMask)).labelsHidden().toggleStyle(.checkbox)
        }
    }

    private func bitBinding(_ mask: Int) -> Binding<Bool> {
        Binding(
            get: { (modeBits & mask) != 0 },
            set: { enabled in
                if enabled { modeBits |= mask } else { modeBits &= ~mask }
            }
        )
    }

    private var checksumsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if computingHash {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Computing MD5, SHA-1, and SHA-256 hashes...")
                        .font(.system(size: 12))
                }
                .padding(.top, 20)
            } else if let hashError {
                Text("Error: \(hashError)")
                    .foregroundStyle(.red)
            } else if let checksums {
                hashRow(title: "MD5", value: checksums.md5)
                hashRow(title: "SHA-1", value: checksums.sha1)
                hashRow(title: "SHA-256", value: checksums.sha256)

                Divider()

                HStack(spacing: 8) {
                    TextField("Paste expected hash to verify...", text: $verifyHashInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))

                    let cleaned = verifyHashInput.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if !cleaned.isEmpty {
                        let match = (cleaned == checksums.md5 || cleaned == checksums.sha1 || cleaned == checksums.sha256)
                        Label(match ? "Match!" : "Mismatch", systemImage: match ? "checkmark.seal.fill" : "xmark.octagon.fill")
                            .foregroundStyle(match ? .green : .red)
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
            }
        }
        .onAppear {
            guard checksums == nil && !computingHash && !item.isFolder else { return }
            computingHash = true
            let url = item.url
            Task.detached(priority: .userInitiated) {
                do {
                    let result = try computeChecksums(for: url)
                    await MainActor.run {
                        checksums = result
                        computingHash = false
                    }
                } catch {
                    await MainActor.run {
                        hashError = error.localizedDescription
                        computingHash = false
                    }
                }
            }
        }
    }

    private func hashRow(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(value, forType: .string)
                }
                .font(.system(size: 10.5))
            }
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .padding(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(4)
        }
    }
}

// MARK: - Batch Rename Modal Sheet

struct BatchRenameSheet: View {
    let items: [FileItem]
    @ObservedObject var workspace: WorkspaceModel
    @Environment(\.dismiss) private var dismiss

    @State private var config = BatchRenameConfig()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Batch Rename (\(items.count) items)")
                .font(.system(size: 16, weight: .semibold))

            Picker("Mode:", selection: $config.mode) {
                ForEach(BatchRenameConfig.Mode.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)

            Group {
                switch config.mode {
                case .replace:
                    HStack(spacing: 10) {
                        TextField("Find text...", text: $config.findText)
                        Text("→")
                        TextField("Replace with...", text: $config.replaceText)
                    }
                case .prefixSuffix:
                    HStack(spacing: 10) {
                        TextField("Prefix before name...", text: $config.prefixText)
                        TextField("Suffix before extension...", text: $config.suffixText)
                    }
                case .sequence:
                    HStack(spacing: 10) {
                        TextField("Base name", text: $config.sequenceBase)
                        Stepper("Start: \(config.sequenceStart)", value: $config.sequenceStart, in: 0...9999)
                        Stepper("Digits: \(config.sequenceDigits)", value: $config.sequenceDigits, in: 1...6)
                    }
                case .changeCase:
                    Picker("Style:", selection: $config.caseStyle) {
                        ForEach(BatchRenameConfig.CaseStyle.allCases) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .textFieldStyle(.roundedBorder)

            Divider()

            Text("Live Preview")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            ScrollView {
                VStack(spacing: 4) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        let newName = config.previewName(for: item.name, index: index, isFolder: item.isFolder)
                        HStack {
                            Text(item.name)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .lineLimit(1)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Text(newName)
                                .fontWeight(newName != item.name ? .semibold : .regular)
                                .foregroundStyle(newName != item.name ? windowsBlue : .primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .lineLimit(1)
                        }
                        .font(.system(size: 12))
                        .padding(.vertical, 2)
                    }
                }
                .padding(8)
            }
            .frame(height: 210)
            .background(Color(nsColor: .textBackgroundColor))
            .overlay(Rectangle().strokeBorder(Color.gray.opacity(0.3)))

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button("Rename All") {
                    workspace.applyBatchRename(items: items, config: config)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}


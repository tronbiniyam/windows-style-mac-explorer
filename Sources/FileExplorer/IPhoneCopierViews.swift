import AppKit
import SwiftUI

struct IPhoneCopierDashboardView: View {
    @ObservedObject var workspace: WorkspaceModel
    @ObservedObject var copier: ResumableDeviceCopierManager

    private var destinationAvailableBytes: Int64? {
        var probe = copier.destinationFolder
        while probe.path != "/" && !FileManager.default.fileExists(atPath: probe.path) {
            probe = probe.deletingLastPathComponent()
        }
        let vals = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let avail = vals?.volumeAvailableCapacityForImportantUsage ?? Int64(vals?.volumeAvailableCapacity ?? 0)
        return avail > 0 ? avail : nil
    }

    private var filteredTotalBytes: Int64 {
        copier.filteredTotalBytes
    }

    private var selectedTotalBytes: Int64 {
        guard !copier.selectedItemIDs.isEmpty else { return filteredTotalBytes }
        let ids = copier.selectedItemIDs
        return copier.allSourceItems.reduce(into: Int64(0)) { acc, it in
            if ids.contains(it.id) { acc += it.byteSize }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Pipeline Configuration + Live Progress Area
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 14) {
                    sourceCard
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(windowsBlue)
                        .padding(.top, 42)
                    destinationCard
                }

                optionsAndActionToolbar

                if shouldShowProgressCard {
                    liveTransferProgressCard
                }
            }
            .padding(14)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))

            Divider()

            // Browsable Media / File Catalog with Live Copied / Partial (.part) Badges
            catalogListHeader
            Divider()
            catalogListBody
        }
        .background(Color(nsColor: .textBackgroundColor))
        .onAppear {
            copier.startDeviceBrowser()
            copier.loadExistingManifestIfPresent(in: copier.destinationFolder)
        }
    }

    private var shouldShowProgressCard: Bool {
        if copier.runState != .idle && copier.runState != .scanning { return true }
        return copier.savedManifest != nil
    }

    // MARK: 1. Source Card (iPhone / iPad USB vs Any Folder / Drive)

    private var sourceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("1. Source Device or Folder", systemImage: "iphone.and.arrow.forward")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(windowsBlue)

                Spacer()

                Picker("", selection: $copier.selectedSourceModeIsFolder) {
                    Text("iPhone / iPad (USB)").tag(false)
                    Text("Folder / Drive").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 215)
            }

            if !copier.selectedSourceModeIsFolder {
                if copier.connectedDevices.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "cable.connector")
                            .font(.system(size: 22))
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("No iPhone or iPad detected on USB")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Connect your iPhone via USB cable, unlock it, and tap \"Trust\". Or switch to Folder / Drive mode to copy between drives with auto-resume.")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                } else {
                    HStack(spacing: 8) {
                        Picker("Device:", selection: Binding(
                            get: { copier.selectedDeviceID ?? copier.connectedDevices.first?.id ?? "" },
                            set: { copier.selectedDeviceID = $0 }
                        )) {
                            ForEach(copier.connectedDevices) { dev in
                                Text("📱 \(dev.name)").tag(dev.id)
                            }
                        }
                        .labelsHidden()

                        if let dev = copier.activeDevice {
                            if let bat = dev.batteryLevel {
                                Text("🔋 \(bat)%")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.green.opacity(0.14)))
                            }
                            Button {
                                dev.openSessionAndCatalog()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11))
                            }
                            .buttonStyle(.borderless)
                            .help("Reload iPhone catalog")
                        }
                    }

                    if let dev = copier.activeDevice {
                        HStack(spacing: 6) {
                            if dev.isScanningCatalog {
                                ProgressView()
                                    .controlSize(.small)
                                    .scaleEffect(0.65)
                            } else {
                                Image(systemName: dev.isLocked ? "lock.fill" : "checkmark.circle.fill")
                                    .foregroundStyle(dev.isLocked ? .orange : .green)
                                    .font(.system(size: 11))
                            }
                            Text(dev.statusMessage)
                                .font(.system(size: 11))
                                .foregroundStyle(dev.isLocked ? .orange : .secondary)
                                .lineLimit(2)
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(copier.customSourceFolder.map(displayName) ?? "Choose a Source Folder or Drive")
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        Text(copier.customSourceFolder?.path ?? "Supports full mid-file .part resume across external drives")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button("Choose Source...") {
                        pickFolder(prompt: "Select Source Folder") { url in
                            copier.setCustomSourceFolder(url)
                        }
                    }
                    .font(.system(size: 11.5))
                }
                .padding(.vertical, 4)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
    }

    // MARK: 2. Destination Storage Card (External SSD / USB Drive / Mac Folder)

    private var destinationCard: some View {
        let volumes = VolumeInfo.mountedVolumes()
        let avail = destinationAvailableBytes
        let plannedBytes = copier.selectedItemIDs.isEmpty ? filteredTotalBytes : selectedTotalBytes
        let lowSpace = (avail != nil && plannedBytes > (avail ?? 0))

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("2. Destination Storage (Mac or External Drive)", systemImage: "externaldrive.fill.badge.checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(windowsBlue)

                Spacer()

                if let avail {
                    Text(lowSpace ? "⚠️ Need \(plannedBytes.formatted(.byteCount(style: .file))), \(avail.formatted(.byteCount(style: .file))) free" : "✓ \(avail.formatted(.byteCount(style: .file))) free")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(lowSpace ? .red : .green)
                }
            }

            HStack(spacing: 8) {
                FileIcon(url: copier.destinationFolder, size: 22, isFolder: true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(copier.destinationFolder.lastPathComponent)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Text(copier.destinationFolder.path)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()

                Button("Browse...") {
                    pickFolder(prompt: "Choose Destination Storage Folder", canCreate: true) { url in
                        copier.setDestinationFolder(url)
                    }
                }
                .font(.system(size: 11.5))

                Button {
                    try? FileManager.default.createDirectory(at: copier.destinationFolder, withIntermediateDirectories: true)
                    workspace.activePane.newTab(at: copier.destinationFolder)
                } label: {
                    Image(systemName: "arrow.up.forward.square")
                }
                .buttonStyle(.borderless)
                .help("Open destination folder in a new Explorer tab")
            }

            // Quick 1-Click Mounted Storage Drives Strip (External SSDs, USB Drives, Macintosh HD)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text("Drives:")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)

                    ForEach(volumes) { vol in
                        let targetOnVol = vol.url.path == "/"
                            ? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/iPhone Transfers")
                            : vol.url.appendingPathComponent("iPhone Transfers")
                        let isSelectedDrive = vol.url.path == "/"
                            ? !copier.destinationFolder.path.hasPrefix("/Volumes/")
                            : copier.destinationFolder.path.hasPrefix(vol.url.path)

                        Button {
                            copier.setDestinationFolder(targetOnVol)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: vol.isRemovable ? "externaldrive.fill" : "internaldrive")
                                    .font(.system(size: 10))
                                Text("\(vol.name) (\(vol.availableBytes.formatted(.byteCount(style: .file))) free)")
                                    .font(.system(size: 10.5, weight: isSelectedDrive ? .semibold : .regular))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                Capsule().fill(isSelectedDrive ? windowsBlue.opacity(0.16) : Color.primary.opacity(0.06))
                            )
                            .overlay(
                                Capsule().strokeBorder(isSelectedDrive ? windowsBlue.opacity(0.5) : Color.clear, lineWidth: 0.8)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
    }

    // MARK: 3. Options & Start / Pause / Resume Action Bar

    private var optionsAndActionToolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                Text("Filter:")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize()
                Picker("", selection: $copier.mediaFilter) {
                    ForEach(CopierMediaFilter.allCases) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
            }

            if copier.availableDeviceFolders.count > 2 {
                HStack(spacing: 5) {
                    Text("Folder:")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    Picker("", selection: $copier.deviceFolderFilter) {
                        ForEach(copier.availableDeviceFolders, id: \.self) { folder in
                            Text(folder).tag(folder)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 145)
                }
            }

            HStack(spacing: 5) {
                Text("Organize:")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize()
                Picker("", selection: $copier.organization) {
                    ForEach(CopierFolderOrganization.allCases) { org in
                        Text(org.rawValue).tag(org)
                    }
                }
                .labelsHidden()
                .frame(width: 175)
            }

            Toggle("Auto-resume when reconnected", isOn: $copier.autoResumeOnReconnect)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
                .fixedSize()

            Spacer()

            // Primary Start / Pause / Resume Controls
            if copier.runState == .copying {
                Button {
                    copier.togglePause()
                } label: {
                    Label("Pause", systemImage: "pause.fill")
                }

                Button(role: .destructive) {
                    copier.cancelAndKeepCompleted(discardCurrentPartFile: false)
                } label: {
                    Label("Stop (Save Progress)", systemImage: "stop.fill")
                }
            } else if copier.runState == .paused {
                Button {
                    copier.togglePause()
                } label: {
                    Label("Resume Copy", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)

                Button {
                    copier.cancelAndKeepCompleted(discardCurrentPartFile: false)
                } label: {
                    Text("Stop")
                }
            } else {
                if !copier.selectedItemIDs.isEmpty {
                    Button {
                        copier.startOrResumeCopy(onlySelected: true)
                    } label: {
                        Label(
                            "Copy Selected (\(copier.selectedItemIDs.count) • \(selectedTotalBytes.formatted(.byteCount(style: .file))))",
                            systemImage: "checkmark.circle.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(windowsBlue)
                }

                let isResumeReady: Bool = {
                    if case .interrupted = copier.runState { return true }
                    return copier.savedManifest != nil
                }()

                Button {
                    copier.startOrResumeCopy(onlySelected: false)
                } label: {
                    Label(
                        isResumeReady
                            ? "Resume Copy (\(copier.filteredSourceItems.count.formatted()) remaining)"
                            : (copier.selectedItemIDs.isEmpty
                                ? "Start Copy (\(copier.filteredSourceItems.count.formatted()) files • \(filteredTotalBytes.formatted(.byteCount(style: .file))))"
                                : "Copy All Shown (\(copier.filteredSourceItems.count.formatted()))"),
                        systemImage: isResumeReady ? "play.circle.fill" : "arrow.down.doc.fill"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(isResumeReady ? .green : (copier.selectedItemIDs.isEmpty ? windowsBlue : .secondary))
                .disabled(copier.filteredSourceItems.isEmpty)
            }
        }
    }

    // MARK: 4. Live Transfer Progress, MB/s Graph & Disconnection Resume Banner

    private var liveTransferProgressCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Interrupted / Saved Resume Banner
            if case let .interrupted(reason) = copier.runState {
                HStack(spacing: 10) {
                    Image(systemName: "bolt.horizontal.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Transfer Paused Safely — Partial .part Progress Saved on Storage!")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(.orange)
                        Text(reason)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        copier.startOrResumeCopy()
                    } label: {
                        Label("Resume Now", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.10)))
            } else if copier.runState == .idle, let saved = copier.savedManifest {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.clockwise.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Previous Incomplete Transfer Found for \"\(saved.sourceDisplayName)\"")
                            .font(.system(size: 12.5, weight: .bold))
                        Text("\(saved.completedFileIDs.count) of \(saved.totalFiles) files already finished. Click Resume to skip finished files and continue any partial .part video/file from where it stopped.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Dismiss") {
                        copier.cancelAndKeepCompleted(discardCurrentPartFile: true)
                    }
                    .font(.system(size: 11))
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.green.opacity(0.09)))
            } else if case let .completed(copied, skipped, resumed) = copier.runState {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.green)
                    Text("Transfer Complete! \(copied) copied • \(skipped) existing skipped • \(resumed) partial .part file\(resumed == 1 ? "" : "s") resumed seamlessly.")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.green)
                    Spacer()
                    Button("Open Folder") {
                        workspace.activePane.go(to: copier.destinationFolder)
                    }
                    .font(.system(size: 11.5))
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.green.opacity(0.10)))
            }

            if copier.runState == .copying || copier.runState == .paused || isInterruptedState {
                HStack(spacing: 16) {
                    // Left: Dual File + Overall Progress Bars
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("\(Int(copier.overallProgressFraction * 100))% Overall (\(copier.filesProcessed) / \(copier.filesTotal) files)")
                                .font(.system(size: 12.5, weight: .bold))
                            Spacer()
                            if let eta = copier.etaText {
                                Text(eta)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(windowsBlue)
                            }
                            Text("\(copier.bytesCopiedTotal.formatted(.byteCount(style: .file))) / \(copier.bytesTargetTotal.formatted(.byteCount(style: .file)))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        // Overall Progress Bar
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.10))
                                Capsule()
                                    .fill(copier.runState == .paused || isInterruptedState ? AnyShapeStyle(Color.orange) : AnyShapeStyle(fluentAccentGradient))
                                    .frame(width: max(6, geo.size.width * copier.overallProgressFraction))
                            }
                        }
                        .frame(height: 8)

                        // Current File Progress + Resumed Offset Note
                        HStack {
                            Text("Current: \(copier.currentFileName.isEmpty ? "—" : copier.currentFileName) (\(Int(copier.currentFileProgress * 100))%)")
                                .font(.system(size: 11))
                                .lineLimit(1)
                            if copier.currentFileResumedOffset > 0 {
                                Text("• Resumed at \(copier.currentFileResumedOffset.formatted(.byteCount(style: .file)))")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.green)
                            }
                            Spacer()
                            Text("Skipped: \(copier.skippedAlreadyCopied) • Resumed .part: \(copier.resumedPartialFiles)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Capsule()
                                    .fill(Color.green.opacity(0.8))
                                    .frame(width: max(4, geo.size.width * copier.currentFileProgress))
                            }
                        }
                        .frame(height: 5)
                    }
                    .frame(maxWidth: .infinity)

                    // Right: Live MB/s Throughput Sparkline Graph
                    ThroughputSparklineView(
                        samples: copier.speedHistoryMBps,
                        currentMBps: copier.currentSpeedMBps,
                        peakMBps: copier.peakSpeedMBps,
                        isPaused: copier.runState == .paused || isInterruptedState,
                        isVerifying: false
                    )
                    .frame(width: 255)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(windowsBlue.opacity(0.28), lineWidth: 1))
    }

    private var isInterruptedState: Bool {
        if case .interrupted = copier.runState { return true }
        return false
    }

    // MARK: 5. Media & File Catalog Table

    private var catalogListHeader: some View {
        let items = copier.filteredSourceItems
        return HStack(spacing: 12) {
            Text("\(itemCount(items.count)) shown (\(filteredTotalBytes.formatted(.byteCount(style: .file))))")
                .font(.system(size: 12, weight: .semibold))

            Button("Select All Shown") {
                copier.selectedItemIDs = Set(items.map(\.id))
            }
            .font(.system(size: 11))
            .disabled(items.isEmpty)

            if !copier.selectedItemIDs.isEmpty {
                Button("Clear Selection (\(copier.selectedItemIDs.count))") {
                    copier.selectedItemIDs.removeAll()
                }
                .font(.system(size: 11))
            }

            Spacer()

            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("Filter by filename (e.g. IMG_ or .MOV)", text: $copier.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(width: 240)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor)))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.35))
    }

    private var catalogListBody: some View {
        let items = copier.filteredSourceItems

        return Group {
            if copier.runState == .scanning || (copier.activeDevice?.isScanningCatalog == true && items.isEmpty) {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(copier.activeDevice?.statusMessage ?? "Scanning source files...")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if items.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: copier.allSourceItems.isEmpty ? "iphone.radiowaves.left.and.right" : "checkmark.circle")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(.secondary.opacity(0.6))
                    Text(
                        copier.allSourceItems.isEmpty
                            ? "Connect your iPhone via USB (or pick a Source Folder above) to view files"
                            : "All \(copier.allSourceItems.count) files are already copied to the destination!"
                    )
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(items) { item in
                            copierItemRow(item)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
            }
        }
    }

    private func copierItemRow(_ item: PortableTransferItem) -> some View {
        let isSelected = copier.selectedItemIDs.contains(item.id)
        let destState = copier.destinationState(for: item)
        let thumb = copier.activeDevice?.thumbnails[item.id]

        return HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { isSelected },
                set: { checked in
                    if checked {
                        copier.selectedItemIDs.insert(item.id)
                    } else {
                        copier.selectedItemIDs.remove(item.id)
                    }
                }
            ))
            .labelsHidden()
            .toggleStyle(.checkbox)

            Group {
                if let thumb {
                    Image(nsImage: thumb)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 34, height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                } else {
                    let badgeColor: Color = item.category == .video ? .purple : (item.category == .audio ? .orange : windowsBlue)
                    let badgeIcon: String = item.category == .video ? "video.fill" : (item.category == .photo ? "photo" : (item.category == .audio ? "waveform" : "doc.fill"))
                    ZStack {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(badgeColor.opacity(0.13))
                            .frame(width: 34, height: 34)
                        Image(systemName: badgeIcon)
                            .font(.system(size: 14))
                            .foregroundStyle(badgeColor)
                    }
                }
            }
            .onAppear {
                if thumb == nil {
                    item.requestThumbnailHandler?()
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    Text(item.category.rawValue)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(item.category == .video ? .purple : .secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }
                Text("\(item.deviceFolderLabel) • \(item.createdDate.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // Destination Resume / Copied Status Badge
            switch destState {
            case .completedOnDisk:
                Label("Already Copied", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.green.opacity(0.12)))
            case let .partialBytes(savedBytes):
                let pct = item.byteSize > 0 ? Int((Double(savedBytes) / Double(item.byteSize)) * 100) : 0
                Label("Resumable (\(pct)% • \(savedBytes.formatted(.byteCount(style: .file))) saved)", systemImage: "arrow.clockwise.circle.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.orange.opacity(0.13)))
            case .notCopied:
                Text("New")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(windowsBlue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(windowsBlue.opacity(0.12)))
            }

            Text(item.byteSize.formatted(.byteCount(style: .file)))
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 85, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? windowsBlue.opacity(0.14) : Color(nsColor: .controlBackgroundColor).opacity(0.35))
        )
    }

    private func pickFolder(prompt: String, canCreate: Bool = false, onPicked: (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = canCreate
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        if panel.runModal() == .OK, let url = panel.url {
            onPicked(url)
        }
    }
}


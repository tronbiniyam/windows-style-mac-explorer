import AppKit
import SwiftUI

// MARK: - 1. Windows 10/11 Style Live MB/s Throughput Area Graph

struct ThroughputSparklineView: View {
    let samples: [Double]
    let currentMBps: Double
    let peakMBps: Double
    let isPaused: Bool
    let isVerifying: Bool

    private var accentColor: Color {
        if isPaused { return .orange }
        if isVerifying { return windowsBlue }
        return Color(red: 0.12, green: 0.68, blue: 0.36)
    }

    var body: some View {
        let maxVal = max(peakMBps, samples.max() ?? 1.0, 1.0)

        ZStack(alignment: .topLeading) {
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height

                // Background subtle gridlines
                Path { p in
                    for frac in [0.25, 0.5, 0.75] {
                        let y = h * frac
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: w, y: y))
                    }
                    for frac in [0.25, 0.5, 0.75] {
                        let x = w * frac
                        p.move(to: CGPoint(x: x, y: 0))
                        p.addLine(to: CGPoint(x: x, y: h))
                    }
                }
                .stroke(Color.primary.opacity(0.08), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))

                if samples.count >= 2 {
                    let stepX = w / CGFloat(samples.count - 1)

                    // Filled Area
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: h))
                        for (idx, val) in samples.enumerated() {
                            let x = CGFloat(idx) * stepX
                            let norm = min(1.0, max(0.0, val / (maxVal * 1.12)))
                            let y = h - (CGFloat(norm) * (h - 6))
                            p.addLine(to: CGPoint(x: x, y: y))
                        }
                        p.addLine(to: CGPoint(x: w, y: h))
                        p.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [accentColor.opacity(0.36), accentColor.opacity(0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    // Crisp Top Stroke Line
                    Path { p in
                        for (idx, val) in samples.enumerated() {
                            let x = CGFloat(idx) * stepX
                            let norm = min(1.0, max(0.0, val / (maxVal * 1.12)))
                            let y = h - (CGFloat(norm) * (h - 6))
                            if idx == 0 {
                                p.move(to: CGPoint(x: x, y: y))
                            } else {
                                p.addLine(to: CGPoint(x: x, y: y))
                            }
                        }
                    }
                    .stroke(accentColor, lineWidth: 1.8)
                }
            }

            HStack {
                Text(
                    isPaused ? "Paused"
                        : isVerifying ? "Verifying SHA-256..."
                        : String(format: "Speed: %.1f MB/s", currentMBps)
                )
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(accentColor)

                Spacer()

                if peakMBps > 0 {
                    Text(String(format: "Peak: %.1f MB/s", peakMBps))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
        }
        .frame(height: 62)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(accentColor.opacity(0.35), lineWidth: 0.9)
        )
    }
}

// MARK: - 2. Floating Transfer Queue Overlay Card

struct FloatingTransferQueueView: View {
    @ObservedObject var manager: TransferQueueManager

    var body: some View {
        if manager.showQueuePanel && !manager.jobs.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                headerBar

                if !manager.isPanelMinimized {
                    Divider()

                    if let primaryJob = manager.latestActiveJob {
                        TransferJobHeroCard(job: primaryJob, manager: manager)
                            .padding(12)
                    }

                    if manager.jobs.count > 1 {
                        Divider()
                        ScrollView {
                            VStack(spacing: 6) {
                                ForEach(manager.jobs.reversed()) { job in
                                    if job.id != manager.latestActiveJob?.id {
                                        TransferJobCompactRow(job: job, manager: manager)
                                    }
                                }
                            }
                            .padding(10)
                        }
                        .frame(maxHeight: 130)
                    }

                    Divider()
                    footerBar
                }
            }
            .frame(width: 375)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
            .padding(.trailing, 16)
            .padding(.bottom, 38)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.left.arrow.right.square.fill")
                .font(.system(size: 14))
                .foregroundStyle(windowsBlue)

            Text(
                manager.activeOrPendingCount > 0
                    ? "Transfer Queue (\(manager.activeOrPendingCount) active)"
                    : "Transfers Completed"
            )
            .font(.system(size: 12, weight: .semibold))

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    manager.isPanelMinimized.toggle()
                }
            } label: {
                Image(systemName: manager.isPanelMinimized ? "chevron.up" : "minus")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(manager.isPanelMinimized ? "Expand queue" : "Minimize queue")

            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    manager.showQueuePanel = false
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("Hide panel (transfers continue in background)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var footerBar: some View {
        HStack {
            Toggle(isOn: $manager.verifiedCopyEnabled) {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.shield.fill")
                        .foregroundStyle(manager.verifiedCopyEnabled ? .green : .secondary)
                    Text("Verify SHA-256")
                        .font(.system(size: 11))
                }
            }
            .toggleStyle(.checkbox)
            .help("Verify copied files bit-for-bit on disk with SHA-256")

            Spacer()

            if manager.jobs.contains(where: { $0.state.isTerminal }) {
                Button("Clear Finished") {
                    manager.clearCompleted()
                }
                .font(.system(size: 11))
                .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }
}

private struct TransferJobHeroCard: View {
    @ObservedObject var job: TransferJob
    @ObservedObject var manager: TransferQueueManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("\(Int(job.progressFraction * 100))% complete")
                            .font(.system(size: 13.5, weight: .bold))
                        if job.verifyChecksum {
                            HStack(spacing: 3) {
                                Image(systemName: "checkmark.shield.fill")
                                Text(job.state == .completed ? "Verified (\(job.verifiedFilesCount))" : "SHA-256")
                            }
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.green.opacity(0.14)))
                        }
                    }
                    Text(job.title)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                // Pause / Resume + Cancel Controls
                if !job.state.isTerminal {
                    HStack(spacing: 6) {
                        Button {
                            manager.togglePause(job)
                        } label: {
                            Image(systemName: job.state == .paused ? "play.fill" : "pause.fill")
                                .font(.system(size: 11))
                                .frame(width: 26, height: 24)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .disabled(job.state == .awaitingConflict || job.state == .verifying)
                        .help(job.state == .paused ? "Resume transfer" : "Pause transfer")

                        Button {
                            manager.cancel(job)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(.red)
                                .frame(width: 26, height: 24)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.red.opacity(0.10)))
                        }
                        .buttonStyle(.plain)
                        .help("Cancel transfer")
                    }
                }
            }

            // Live MB/s Throughput Sparkline Graph
            ThroughputSparklineView(
                samples: job.speedHistoryMBps,
                currentMBps: job.currentSpeedMBps,
                peakMBps: job.peakSpeedMBps,
                isPaused: job.state == .paused,
                isVerifying: job.state == .verifying
            )

            // Progress Bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10))
                    Capsule()
                        .fill(
                            job.state == .paused
                                ? AnyShapeStyle(Color.orange)
                                : AnyShapeStyle(fluentAccentGradient)
                        )
                        .frame(width: max(4, geo.size.width * job.progressFraction))
                }
            }
            .frame(height: 6)

            // Item name, bytes & ETA footer
            HStack {
                Text(statusDescription)
                    .font(.system(size: 10.5))
                    .foregroundStyle(statusColor)
                    .lineLimit(1)

                Spacer()

                if let eta = job.etaString {
                    Text(eta)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                } else if job.totalBytes > 1 {
                    Text("\(job.bytesTransferred.formatted(.byteCount(style: .file))) / \(job.totalBytes.formatted(.byteCount(style: .file)))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var statusDescription: String {
        switch job.state {
        case .queued: return "Queued..."
        case .running: return "Item: \(job.currentFileName)"
        case .paused: return "Paused on \(job.currentFileName)"
        case .awaitingConflict: return "Waiting for conflict resolution..."
        case .verifying: return "Verifying SHA-256 checksum on disk..."
        case .completed: return "Completed (\(itemCount(job.completedItems)))"
        case .cancelled: return "Cancelled"
        case let .failed(msg): return "Failed: \(msg)"
        }
    }

    private var statusColor: Color {
        switch job.state {
        case .completed: return .green
        case .paused, .awaitingConflict: return .orange
        case .failed, .cancelled: return .red
        default: return .secondary
        }
    }
}

private struct TransferJobCompactRow: View {
    @ObservedObject var job: TransferJob
    @ObservedObject var manager: TransferQueueManager

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: iconName)
                .font(.system(size: 11))
                .foregroundStyle(iconColor)

            VStack(alignment: .leading, spacing: 1) {
                Text(job.title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Text("\(Int(job.progressFraction * 100))% • \(labelString)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if job.state == .queued {
                Button {
                    manager.cancel(job)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
    }

    private var iconName: String {
        switch job.state {
        case .completed: return "checkmark.circle.fill"
        case .cancelled, .failed: return "xmark.circle.fill"
        case .queued: return "clock.fill"
        default: return "arrow.triangle.2.circlepath"
        }
    }

    private var iconColor: Color {
        switch job.state {
        case .completed: return .green
        case .cancelled, .failed: return .red
        default: return windowsBlue
        }
    }

    private var labelString: String {
        switch job.state {
        case .completed: return job.verifyChecksum ? "Done • SHA-256 Verified" : "Done"
        case .queued: return "Waiting in queue"
        case .cancelled: return "Cancelled"
        case let .failed(err): return err
        default: return job.currentFileName
        }
    }
}

// MARK: - 3. Smart Conflict Resolution Dialog (Replace / Skip / Keep Both / Compare)

struct ConflictResolutionSheet: View {
    @ObservedObject var conflict: FileConflictPrompt
    @State private var applyToAll: Bool = false
    @State private var showComparison: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Replace or Skip Files")
                        .font(.system(size: 16, weight: .bold))
                    Text("The destination already has an item named \"\(conflict.destinationItem.name)\".")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            // Side-by-Side Source vs Existing Destination Cards
            HStack(spacing: 12) {
                conflictFileCard(
                    heading: conflict.isMove ? "Incoming (Moving)" : "Incoming (Source)",
                    item: conflict.sourceItem,
                    isNewer: conflict.sourceIsNewer,
                    isLarger: conflict.sourceIsLarger
                )

                conflictFileCard(
                    heading: "Existing in Destination",
                    item: conflict.destinationItem,
                    isNewer: conflict.destIsNewer,
                    isLarger: conflict.destIsLarger
                )
            }

            // Compare Toggle & SHA-256 / Diff Inspector
            DisclosureGroup(isExpanded: $showComparison) {
                comparisonPanel
                    .padding(.top, 8)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .foregroundStyle(windowsBlue)
                    Text("Compare Contents (SHA-256 Hash & Text Diff)")
                        .font(.system(size: 12, weight: .semibold))
                }
            }
            .onChange(of: showComparison) { expanded in
                if expanded {
                    conflict.runComparison()
                }
            }

            if conflict.remainingConflictsHint > 0 {
                Toggle(
                    "Do this for the next \(conflict.remainingConflictsHint) conflict\(conflict.remainingConflictsHint == 1 ? "" : "s")",
                    isOn: $applyToAll
                )
                .toggleStyle(.checkbox)
                .font(.system(size: 12))
            }

            Divider()

            // Action Buttons: Cancel | Skip | Keep Both | Replace
            HStack(spacing: 10) {
                Button("Cancel Transfer", role: .cancel) {
                    conflict.resolve(decision: .cancel, applyToAll: true)
                }

                Spacer()

                Button {
                    conflict.resolve(decision: .skip, applyToAll: applyToAll)
                } label: {
                    Label("Skip", systemImage: "forward.end")
                }

                Button {
                    conflict.resolve(decision: .keepBoth, applyToAll: applyToAll)
                } label: {
                    Label("Keep Both", systemImage: "plus.square.on.square")
                }

                Button {
                    conflict.resolve(decision: .replace, applyToAll: applyToAll)
                } label: {
                    Label("Replace", systemImage: "arrow.triangle.2.circlepath")
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 600)
    }

    private func conflictFileCard(heading: String, item: FileItem, isNewer: Bool, isLarger: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(heading.uppercased())
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                FileThumbnailView(item: item, size: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)

                    HStack(spacing: 5) {
                        Text(item.isFolder ? "Folder" : item.size.formatted(.byteCount(style: .file)))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        if isLarger && !item.isFolder {
                            badgePill("Larger", color: windowsBlue)
                        }
                    }

                    HStack(spacing: 5) {
                        Text(item.modified.formatted(date: .abbreviated, time: .shortened))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        if isNewer {
                            badgePill("Newer", color: .green)
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            Text(item.url.deletingLastPathComponent().path)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(isNewer ? Color.green.opacity(0.45) : Color.primary.opacity(0.10), lineWidth: 1)
        )
    }

    private func badgePill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.14)))
    }

    @ViewBuilder
    private var comparisonPanel: some View {
        if conflict.isComparing {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Computing SHA-256 hashes & comparing contents...")
                    .font(.system(size: 11.5))
            }
            .padding(8)
        } else if let err = conflict.compareError {
            Text(err)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        } else if let comp = conflict.comparison {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: comp.areIdentical ? "checkmark.seal.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(comp.areIdentical ? .green : .orange)
                    Text(comp.areIdentical ? "Files are 100% Bit-Identical (Matching SHA-256)" : "File Contents Differ")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(comp.areIdentical ? .green : .orange)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Incoming SHA-256: \(comp.sourceSHA256)")
                    Text("Existing SHA-256: \(comp.destinationSHA256)")
                }
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

                if let lines = comp.textDiffLines, !lines.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(lines) { line in
                                Text(line.text)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(
                                        line.kind == .added ? Color.green :
                                            line.kind == .removed ? Color.red : Color.primary.opacity(0.75)
                                    )
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(
                                        line.kind == .added ? Color.green.opacity(0.10) :
                                            line.kind == .removed ? Color.red.opacity(0.10) : Color.clear
                                    )
                            }
                        }
                    }
                    .frame(height: 130)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.12)))
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
        }
    }
}

// MARK: - 4. Operation Journal Sheet (Multi-Step ⌘Z / ⇧⌘Z History Log)

struct OperationJournalSheet: View {
    @ObservedObject var journal: UndoRedoJournal
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 18))
                    .foregroundStyle(windowsBlue)
                Text("Operation Journal (Undo / Redo History)")
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                if journal.canUndo || journal.canRedo {
                    Button("Clear History") {
                        journal.clear()
                    }
                    .font(.system(size: 11))
                }
            }

            Divider()

            if !journal.canUndo && !journal.canRedo {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("No recorded operations yet")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 180)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if !journal.redoStack.isEmpty {
                            Text("REDOABLE (⇧⌘Z)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                            ForEach(journal.redoStack.reversed()) { entry in
                                HStack(spacing: 8) {
                                    Image(systemName: "arrow.uturn.forward.circle")
                                        .foregroundStyle(.orange)
                                    Text(entry.title)
                                        .font(.system(size: 12))
                                    Spacer()
                                    Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(7)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.08)))
                            }
                        }

                        if !journal.undoStack.isEmpty {
                            Text("UNDOABLE (⌘Z — Latest First)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                                .padding(.top, 4)
                            ForEach(journal.undoStack.reversed()) { entry in
                                HStack(spacing: 8) {
                                    Image(systemName: entry.icon)
                                        .foregroundStyle(windowsBlue)
                                    Text(entry.title)
                                        .font(.system(size: 12, weight: .medium))
                                    Spacer()
                                    Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(7)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor)))
                            }
                        }
                    }
                }
                .frame(minHeight: 190, maxHeight: 280)
            }

            Divider()

            HStack {
                Button {
                    journal.undo()
                } label: {
                    Label(journal.undoTitle, systemImage: "arrow.uturn.backward")
                }
                .disabled(!journal.canUndo)

                Button {
                    journal.redo()
                } label: {
                    Label(journal.redoTitle, systemImage: "arrow.uturn.forward")
                }
                .disabled(!journal.canRedo)

                Spacer()

                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 480)
    }
}


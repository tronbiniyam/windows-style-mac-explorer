import AppKit
import CryptoKit
import Darwin
import Foundation
import SwiftUI

// MARK: - 1. Multi-Step Undo / Redo Operation Journal

struct OperationRecord: Identifiable {
    let id = UUID()
    let title: String
    let icon: String
    let timestamp: Date
    let undoClosure: () throws -> String?
    let redoClosure: () throws -> String?
}

final class UndoRedoJournal: ObservableObject {
    @Published private(set) var undoStack: [OperationRecord] = []
    @Published private(set) var redoStack: [OperationRecord] = []
    @Published var lastBannerMessage: String?

    private let maxEntries = 100
    var onAfterUndoOrRedo: (() -> Void)?
    var onError: ((String) -> Void)?

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var undoTitle: String { undoStack.last.map { "Undo \($0.title)" } ?? "Undo" }
    var redoTitle: String { redoStack.last.map { "Redo \($0.title)" } ?? "Redo" }

    func record(
        title: String,
        icon: String = "arrow.uturn.backward.circle",
        undo: @escaping () throws -> String?,
        redo: @escaping () throws -> String?
    ) {
        let entry = OperationRecord(
            title: title,
            icon: icon,
            timestamp: Date(),
            undoClosure: undo,
            redoClosure: redo
        )
        undoStack.append(entry)
        if undoStack.count > maxEntries {
            undoStack.removeFirst(undoStack.count - maxEntries)
        }
        redoStack.removeAll()
    }

    func undo() {
        guard let entry = undoStack.popLast() else { return }
        do {
            let note = try entry.undoClosure()
            redoStack.append(entry)
            lastBannerMessage = note ?? "Undid \(entry.title)"
            onAfterUndoOrRedo?()
        } catch {
            onError?("Couldn't undo \(entry.title): \(error.localizedDescription)")
            onAfterUndoOrRedo?()
        }
    }

    func redo() {
        guard let entry = redoStack.popLast() else { return }
        do {
            let note = try entry.redoClosure()
            undoStack.append(entry)
            lastBannerMessage = note ?? "Redid \(entry.title)"
            onAfterUndoOrRedo?()
        } catch {
            onError?("Couldn't redo \(entry.title): \(error.localizedDescription)")
            onAfterUndoOrRedo?()
        }
    }

    func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
    }
}

// MARK: - 2. Smart Conflict Resolution Models & File Comparison

enum ConflictDecision: String, CaseIterable, Identifiable {
    case replace = "Replace"
    case skip = "Skip"
    case keepBoth = "Keep Both"
    case cancel = "Cancel Transfer"

    var id: String { rawValue }
}

struct ConflictResolutionResponse {
    let decision: ConflictDecision
    let applyToAll: Bool
}

struct ConflictComparisonResult: Equatable {
    let sourceSHA256: String
    let destinationSHA256: String
    let areIdentical: Bool
    let textDiffLines: [DiffLine]?

    struct DiffLine: Identifiable, Equatable {
        enum Kind: Equatable { case same, removed, added }
        let id = UUID()
        let kind: Kind
        let text: String
    }
}

final class FileConflictPrompt: Identifiable, ObservableObject {
    let id = UUID()
    let sourceItem: FileItem
    let destinationItem: FileItem
    let remainingConflictsHint: Int
    let isMove: Bool

    @Published var isComparing: Bool = false
    @Published var comparison: ConflictComparisonResult?
    @Published var compareError: String?

    private var continuation: CheckedContinuation<ConflictResolutionResponse, Never>?

    init(
        sourceURL: URL,
        destinationURL: URL,
        remainingConflictsHint: Int,
        isMove: Bool,
        continuation: CheckedContinuation<ConflictResolutionResponse, Never>
    ) {
        self.sourceItem = FileItem(sourceURL)
        self.destinationItem = FileItem(destinationURL)
        self.remainingConflictsHint = remainingConflictsHint
        self.isMove = isMove
        self.continuation = continuation
    }

    var sourceIsNewer: Bool {
        sourceItem.modified > destinationItem.modified.addingTimeInterval(0.5)
    }

    var destIsNewer: Bool {
        destinationItem.modified > sourceItem.modified.addingTimeInterval(0.5)
    }

    var sourceIsLarger: Bool { sourceItem.size > destinationItem.size }
    var destIsLarger: Bool { destinationItem.size > sourceItem.size }

    func resolve(decision: ConflictDecision, applyToAll: Bool) {
        guard let cont = continuation else { return }
        continuation = nil
        cont.resume(returning: ConflictResolutionResponse(decision: decision, applyToAll: applyToAll))
    }

    func runComparison() {
        guard !isComparing && comparison == nil else { return }
        if sourceItem.isFolder || destinationItem.isFolder {
            compareError = "Folder contents can be compared by opening both folders in Dual-Pane view."
            return
        }
        isComparing = true
        let srcURL = sourceItem.url
        let dstURL = destinationItem.url
        let maxTextBytes: Int64 = 256 * 1024
        let canTextDiff = sourceItem.size <= maxTextBytes && destinationItem.size <= maxTextBytes

        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let srcHash = try computeSHA256Only(for: srcURL)
                let dstHash = try computeSHA256Only(for: dstURL)
                let identical = (srcHash == dstHash)

                var diffLines: [ConflictComparisonResult.DiffLine]? = nil
                if !identical && canTextDiff,
                   let srcData = try? Data(contentsOf: srcURL),
                   let dstData = try? Data(contentsOf: dstURL),
                   !srcData.contains(0), !dstData.contains(0),
                   let srcStr = String(data: srcData, encoding: .utf8),
                   let dstStr = String(data: dstData, encoding: .utf8) {
                    diffLines = Self.computeSimpleLineDiff(oldText: dstStr, newText: srcStr)
                }

                let res = ConflictComparisonResult(
                    sourceSHA256: srcHash,
                    destinationSHA256: dstHash,
                    areIdentical: identical,
                    textDiffLines: diffLines
                )
                await MainActor.run { [weak self] in
                    self?.comparison = res
                    self?.isComparing = false
                }
            } catch {
                let msg = error.localizedDescription
                await MainActor.run { [weak self] in
                    self?.compareError = msg
                    self?.isComparing = false
                }
            }
        }
    }

    private static func computeSimpleLineDiff(oldText: String, newText: String) -> [ConflictComparisonResult.DiffLine] {
        let oldLines = Array(oldText.components(separatedBy: .newlines).prefix(120))
        let newLines = Array(newText.components(separatedBy: .newlines).prefix(120))
        let diff = newLines.difference(from: oldLines)

        var removedIndices = Set<Int>()
        var insertedIndices = Set<Int>()
        for change in diff {
            switch change {
            case let .remove(offset, _, _): removedIndices.insert(offset)
            case let .insert(offset, _, _): insertedIndices.insert(offset)
            }
        }

        var output: [ConflictComparisonResult.DiffLine] = []
        let maxCount = max(oldLines.count, newLines.count)
        for i in 0..<maxCount {
            if i < oldLines.count && removedIndices.contains(i) {
                output.append(.init(kind: .removed, text: "- \(oldLines[i])"))
            }
            if i < newLines.count {
                if insertedIndices.contains(i) {
                    output.append(.init(kind: .added, text: "+ \(newLines[i])"))
                } else {
                    output.append(.init(kind: .same, text: "  \(newLines[i])"))
                }
            }
            if output.count >= 120 { break }
        }
        return output
    }
}

func computeSHA256Only(for url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var sha256 = SHA256()
    while autoreleasepool(invoking: {
        guard let chunk = try? handle.read(upToCount: 1024 * 1024), !chunk.isEmpty else { return false }
        sha256.update(data: chunk)
        return true
    }) {}
    return sha256.finalize().map { String(format: "%02x", $0) }.joined()
}

// MARK: - 3. Pause/Resume Gate for Background Transfer Workers

actor TransferControlGate {
    private var paused: Bool = false
    private var cancelled: Bool = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func setPaused(_ value: Bool) {
        paused = value
        if !value {
            let pending = waiters
            waiters.removeAll()
            pending.forEach { $0.resume() }
        }
    }

    func cancel() {
        cancelled = true
        paused = false
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume() }
    }

    func isCancelled() -> Bool {
        cancelled
    }

    func isPaused() -> Bool {
        paused
    }

    func waitIfPaused() async -> Bool {
        if cancelled { return false }
        if !paused { return true }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            if !paused || cancelled {
                cont.resume()
            } else {
                waiters.append(cont)
            }
        }
        return !cancelled
    }
}

// MARK: - 4. Transfer Job Model (With Speed History & Verification Stats)

final class TransferJob: ObservableObject, Identifiable {
    enum Kind: String {
        case copy = "Copy"
        case move = "Move"
        case duplicate = "Duplicate"
    }

    enum State: Equatable {
        case queued
        case running
        case paused
        case awaitingConflict
        case verifying
        case completed
        case cancelled
        case failed(String)

        var isTerminal: Bool {
            switch self {
            case .completed, .cancelled, .failed: return true
            default: return false
            }
        }
    }

    let id = UUID()
    let kind: Kind
    let sources: [URL]
    let destinationFolder: URL
    let verifyChecksum: Bool
    let suffixCopyLabel: Bool
    let createdAt = Date()
    let gate = TransferControlGate()

    @Published var state: State = .queued
    @Published var currentFileName: String = "Preparing..."
    @Published var completedItems: Int = 0
    @Published var totalItems: Int
    @Published var bytesTransferred: Int64 = 0
    @Published var totalBytes: Int64 = 0
    @Published var currentSpeedMBps: Double = 0
    @Published var peakSpeedMBps: Double = 0
    @Published var speedHistoryMBps: [Double] = Array(repeating: 0, count: 32)
    @Published var verifiedFilesCount: Int = 0

    init(
        kind: Kind,
        sources: [URL],
        destinationFolder: URL,
        verifyChecksum: Bool,
        suffixCopyLabel: Bool = false
    ) {
        self.kind = kind
        self.sources = sources
        self.destinationFolder = destinationFolder
        self.verifyChecksum = verifyChecksum
        self.suffixCopyLabel = suffixCopyLabel
        self.totalItems = sources.count
    }

    var title: String {
        "\(kind.rawValue) \(itemCount(sources.count)) to \(displayName(destinationFolder))"
    }

    var progressFraction: Double {
        if totalBytes > 0 {
            return min(1.0, max(0.0, Double(bytesTransferred) / Double(totalBytes)))
        }
        guard totalItems > 0 else { return 1.0 }
        return min(1.0, Double(completedItems) / Double(totalItems))
    }

    var etaString: String? {
        guard state == .running, currentSpeedMBps > 0.05, totalBytes > bytesTransferred else { return nil }
        let remainingMB = Double(totalBytes - bytesTransferred) / (1024.0 * 1024.0)
        let secs = Int(ceil(remainingMB / currentSpeedMBps))
        if secs < 60 { return "~\(max(1, secs))s left" }
        return "~\(secs / 60)m \(secs % 60)s left"
    }

    func recordSpeedSample(mbps: Double) {
        let clamped = max(0, mbps)
        let smoothed = currentSpeedMBps == 0 ? clamped : (currentSpeedMBps * 0.45 + clamped * 0.55)
        currentSpeedMBps = smoothed
        if smoothed > peakSpeedMBps { peakSpeedMBps = smoothed }
        speedHistoryMBps.append(smoothed)
        if speedHistoryMBps.count > 36 {
            speedHistoryMBps.removeFirst(speedHistoryMBps.count - 36)
        }
    }
}

// MARK: - 5. Transfer Queue Manager (Chunked Streaming + Verified SHA-256 + Smart Conflicts + Undo Recording)

final class TransferQueueManager: ObservableObject {
    @Published var jobs: [TransferJob] = []
    @Published var showQueuePanel: Bool = false
    @Published var isPanelMinimized: Bool = false
    @Published var verifiedCopyEnabled: Bool = false
    @Published var activeConflict: FileConflictPrompt?

    /// Optional non-interactive policy for automated tests; when `nil`, conflicts prompt the user via `ConflictResolutionSheet`.
    var automatedConflictDecision: ConflictDecision?

    private var isProcessingQueue = false
    weak var undoJournal: UndoRedoJournal?
    var onQueueStateChanged: ((_ isBusy: Bool, _ statusText: String?) -> Void)?
    var onTransferFinishedSelectInFolder: ((_ folder: URL, _ createdPaths: Set<String>) -> Void)?
    var onError: ((String) -> Void)?

    var activeOrPendingCount: Int {
        jobs.filter { !$0.state.isTerminal }.count
    }

    var latestActiveJob: TransferJob? {
        jobs.first { !$0.state.isTerminal } ?? jobs.last
    }

    func enqueue(
        kind: TransferJob.Kind,
        sources: [URL],
        to destinationFolder: URL,
        verifyChecksum: Bool? = nil,
        suffixCopyLabel: Bool = false
    ) -> TransferJob {
        let useVerify = verifyChecksum ?? verifiedCopyEnabled
        let job = TransferJob(
            kind: kind,
            sources: sources,
            destinationFolder: destinationFolder,
            verifyChecksum: useVerify,
            suffixCopyLabel: suffixCopyLabel
        )
        jobs.append(job)
        if sources.count > 1 || useVerify {
            showQueuePanel = true
        }
        notifyAggregateStatus()
        processNextIfNeeded()
        return job
    }

    func togglePause(_ job: TransferJob) {
        if job.state == .running {
            job.state = .paused
            job.currentSpeedMBps = 0
            Task { await job.gate.setPaused(true) }
        } else if job.state == .paused {
            job.state = .running
            Task { await job.gate.setPaused(false) }
        }
        notifyAggregateStatus()
    }

    func cancel(_ job: TransferJob) {
        if job.state == .queued {
            job.state = .cancelled
            notifyAggregateStatus()
            return
        }
        Task { await job.gate.cancel() }
        if let conflict = activeConflict {
            conflict.resolve(decision: .cancel, applyToAll: true)
            activeConflict = nil
        }
    }

    func clearCompleted() {
        jobs.removeAll { $0.state.isTerminal }
        if jobs.isEmpty {
            showQueuePanel = false
        }
    }

    private func notifyAggregateStatus() {
        let running = jobs.filter { !$0.state.isTerminal }
        if let current = running.first {
            let pct = Int(current.progressFraction * 100)
            let speedStr = current.currentSpeedMBps >= 0.1 ? String(format: " • %.1f MB/s", current.currentSpeedMBps) : ""
            onQueueStateChanged?(true, "\(current.kind.rawValue) (\(pct)%)\(speedStr): \(current.currentFileName)")
        } else {
            onQueueStateChanged?(false, nil)
        }
    }

    private func processNextIfNeeded() {
        guard !isProcessingQueue else { return }
        guard let nextJob = jobs.first(where: { $0.state == .queued }) else {
            notifyAggregateStatus()
            return
        }

        isProcessingQueue = true
        nextJob.state = .running
        notifyAggregateStatus()

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            await self.runJob(nextJob)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isProcessingQueue = false
                self.notifyAggregateStatus()
                self.processNextIfNeeded()
            }
        }
    }

    // MARK: Core Worker Execution

    private struct UndoMovePair {
        let originalSource: URL
        let finalDestination: URL
    }

    private struct UndoReplacedPair {
        let targetURL: URL
        var trashedBackupURL: URL
    }

    private func runJob(_ job: TransferJob) async {
        // 1. Pre-scan total byte size across all sources for accurate progress bar & ETA
        let computedTotal = Self.computeTotalBytes(for: job.sources)
        await MainActor.run {
            job.totalBytes = max(1, computedTotal)
            if computedTotal > 8 * 1024 * 1024 {
                self.showQueuePanel = true
            }
        }

        var applyAllDecision: ConflictDecision? = await MainActor.run { self.automatedConflictDecision }
        var createdDestinations: [URL] = []
        var movedPairs: [UndoMovePair] = []
        var replacedBackups: [UndoReplacedPair] = []
        var lastError: String?

        var sampleWindowBytes: Int64 = 0
        var lastSampleTime = ProcessInfo.processInfo.systemUptime

        for (index, source) in job.sources.enumerated() {
            guard await job.gate.waitIfPaused() else {
                await finishCancelled(job)
                return
            }

            let isMove = (job.kind == .move)
            if isMove && source.deletingLastPathComponent().standardizedFileURL.path == job.destinationFolder.standardizedFileURL.path {
                await MainActor.run { job.completedItems = index + 1 }
                continue
            }

            await MainActor.run {
                job.currentFileName = source.lastPathComponent
                self.notifyAggregateStatus()
            }

            // Determine proposed target URL & check for name collision
            let targetURL: URL
            var trashedExistingBackup: URL? = nil

            if job.suffixCopyLabel {
                let ext = source.pathExtension
                let stem = ext.isEmpty ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent
                let copyBase = ext.isEmpty ? "\(stem) copy" : "\(stem) copy.\(ext)"
                targetURL = uniqueURL(copyBase, in: job.destinationFolder)
            } else {
                let candidate = job.destinationFolder.appendingPathComponent(source.lastPathComponent)
                if itemExistsIncludingBrokenSymlink(candidate) {
                    let decision: ConflictDecision
                    if let preset = applyAllDecision {
                        decision = preset
                    } else {
                        let remaining = max(0, job.sources.count - index - 1)
                        let response = await askUserForConflictDecision(
                            job: job,
                            sourceURL: source,
                            destinationURL: candidate,
                            remaining: remaining,
                            isMove: isMove
                        )
                        if response.applyToAll {
                            applyAllDecision = response.decision
                        }
                        decision = response.decision
                    }

                    switch decision {
                    case .cancel:
                        await finishCancelled(job)
                        return
                    case .skip:
                        let skippedBytes = Self.computeTotalBytes(for: [source])
                        await MainActor.run {
                            job.bytesTransferred = min(job.totalBytes, job.bytesTransferred + skippedBytes)
                            job.completedItems = index + 1
                        }
                        continue
                    case .keepBoth:
                        targetURL = uniqueURL(source.lastPathComponent, in: job.destinationFolder)
                    case .replace:
                        // Safely move replaced target to macOS Trash so Undo (⌘Z) can even restore replaced files!
                        var resultingTrash: NSURL?
                        do {
                            try FileManager.default.trashItem(at: candidate, resultingItemURL: &resultingTrash)
                            if let trashed = resultingTrash as URL? {
                                trashedExistingBackup = trashed
                            }
                        } catch {
                            lastError = "Couldn't replace \(candidate.lastPathComponent): \(error.localizedDescription)"
                            continue
                        }
                        targetURL = candidate
                    }
                } else {
                    targetURL = candidate
                }
            }

            // Execute Transfer (Fast Same-Volume Move vs Chunked Streaming Copy + Optional SHA-256 Verification)
            do {
                var verifiedCountDelta = 0
                if isMove && !job.verifyChecksum && Self.areOnSameVolume(source, job.destinationFolder) {
                    let itemBytes = Self.computeTotalBytes(for: [source])
                    try FileManager.default.moveItem(at: source, to: targetURL)
                    await MainActor.run {
                        job.bytesTransferred = min(job.totalBytes, job.bytesTransferred + itemBytes)
                    }
                } else {
                    // Chunked recursive copy with pause/resume, live MB/s sampling & optional SHA-256 integrity check
                    try await copyEntryStreaming(
                        from: source,
                        to: targetURL,
                        job: job,
                        verifiedCount: &verifiedCountDelta,
                        onChunkCopied: { chunkBytes in
                            sampleWindowBytes += Int64(chunkBytes)
                            let now = ProcessInfo.processInfo.systemUptime
                            let elapsed = now - lastSampleTime
                            if elapsed >= 0.14 {
                                let mbps = (Double(sampleWindowBytes) / (1024.0 * 1024.0)) / elapsed
                                let capturedDelta = sampleWindowBytes
                                sampleWindowBytes = 0
                                lastSampleTime = now
                                await MainActor.run {
                                    job.bytesTransferred = min(job.totalBytes, job.bytesTransferred + capturedDelta)
                                    job.recordSpeedSample(mbps: mbps)
                                    self.notifyAggregateStatus()
                                }
                            } else {
                                await MainActor.run {
                                    job.bytesTransferred = min(job.totalBytes, job.bytesTransferred + Int64(chunkBytes))
                                }
                            }
                        }
                    )

                    if isMove {
                        // Only remove source AFTER copy (& optional SHA-256 verification!) succeeded
                        try FileManager.default.removeItem(at: source)
                    }
                }

                if let trashed = trashedExistingBackup {
                    replacedBackups.append(UndoReplacedPair(targetURL: targetURL, trashedBackupURL: trashed))
                }
                if isMove {
                    movedPairs.append(UndoMovePair(originalSource: source, finalDestination: targetURL))
                } else {
                    createdDestinations.append(targetURL)
                }

                let addVerified = verifiedCountDelta
                await MainActor.run {
                    job.verifiedFilesCount += addVerified
                    job.completedItems = index + 1
                }
            } catch TransferAbortError.cancelled {
                try? FileManager.default.removeItem(at: targetURL)
                await finishCancelled(job)
                return
            } catch {
                try? FileManager.default.removeItem(at: targetURL)
                // If we had trashed an existing destination for Replace and the new copy failed, restore the backup!
                if let backup = trashedExistingBackup {
                    try? FileManager.default.moveItem(at: backup, to: targetURL)
                }
                lastError = error.localizedDescription
            }
        }

        let finalCreated = createdDestinations
        let finalMoved = movedPairs
        let finalReplaced = replacedBackups
        let finalErr = lastError

        await MainActor.run {
            job.bytesTransferred = job.totalBytes
            job.currentSpeedMBps = 0
            if let finalErr, finalCreated.isEmpty && finalMoved.isEmpty {
                job.state = .failed(finalErr)
                self.onError?(finalErr)
            } else {
                job.state = .completed
                if let finalErr { self.onError?(finalErr) }
                self.registerUndoEntry(
                    job: job,
                    createdDestinations: finalCreated,
                    movedPairs: finalMoved,
                    replacedBackups: finalReplaced
                )
            }
            let selectSet = Set((finalCreated + finalMoved.map(\.finalDestination)).map(\.path))
            self.onTransferFinishedSelectInFolder?(job.destinationFolder, selectSet)
            self.notifyAggregateStatus()
        }
    }

    private func finishCancelled(_ job: TransferJob) async {
        await MainActor.run {
            job.currentSpeedMBps = 0
            job.state = .cancelled
            self.onTransferFinishedSelectInFolder?(job.destinationFolder, [])
            self.notifyAggregateStatus()
        }
    }

    private func askUserForConflictDecision(
        job: TransferJob,
        sourceURL: URL,
        destinationURL: URL,
        remaining: Int,
        isMove: Bool
    ) async -> ConflictResolutionResponse {
        await MainActor.run {
            job.state = .awaitingConflict
            job.currentSpeedMBps = 0
            self.notifyAggregateStatus()
        }

        let response = await withCheckedContinuation { (cont: CheckedContinuation<ConflictResolutionResponse, Never>) in
            Task { @MainActor in
                self.activeConflict = FileConflictPrompt(
                    sourceURL: sourceURL,
                    destinationURL: destinationURL,
                    remainingConflictsHint: remaining,
                    isMove: isMove,
                    continuation: cont
                )
            }
        }

        await MainActor.run {
            self.activeConflict = nil
            if response.decision != .cancel {
                job.state = .running
            }
            self.notifyAggregateStatus()
        }
        return response
    }

    // MARK: Chunked Recursive Copy + Optional SHA-256 Disk Verification

    private enum TransferAbortError: LocalizedError {
        case cancelled
        case checksumMismatch(String)

        var errorDescription: String? {
            switch self {
            case .cancelled:
                return "Transfer cancelled."
            case let .checksumMismatch(name):
                return "SHA-256 checksum verification failed for \"\(name)\"! Corrupted copy was discarded."
            }
        }
    }

    private func copyEntryStreaming(
        from source: URL,
        to destination: URL,
        job: TransferJob,
        verifiedCount: inout Int,
        onChunkCopied: (Int) async -> Void
    ) async throws {
        guard await job.gate.waitIfPaused() else { throw TransferAbortError.cancelled }

        let attrs = try FileManager.default.attributesOfItem(atPath: source.path)
        let fileType = attrs[.type] as? FileAttributeType

        // 1. Symbolic link
        if fileType == .typeSymbolicLink {
            let linkDest = try FileManager.default.destinationOfSymbolicLink(atPath: source.path)
            try FileManager.default.createSymbolicLink(atPath: destination.path, withDestinationPath: linkDest)
            return
        }

        // 2. Directory (recurse children preserving attributes)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: source.path, isDirectory: &isDir), isDir.boolValue {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            let children = try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil, options: [])
            for child in children {
                let childDest = destination.appendingPathComponent(child.lastPathComponent)
                try await copyEntryStreaming(
                    from: child,
                    to: childDest,
                    job: job,
                    verifiedCount: &verifiedCount,
                    onChunkCopied: onChunkCopied
                )
            }
            Self.copyMetadataAttributes(from: source, attrs: attrs, to: destination)
            return
        }

        // 3. Regular file: 1 MB chunked streaming + inline source SHA-256 + optional post-write SHA-256 disk readback
        await MainActor.run { job.currentFileName = source.lastPathComponent }

        let reader = try FileHandle(forReadingFrom: source)
        defer { try? reader.close() }

        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let writer = try FileHandle(forWritingTo: destination)

        var sourceHasher = SHA256()
        let chunkSize = 1024 * 1024 // 1 MB

        do {
            while true {
                guard await job.gate.waitIfPaused() else {
                    try? writer.close()
                    throw TransferAbortError.cancelled
                }
                let dataOpt: Data? = autoreleasepool {
                    try? reader.read(upToCount: chunkSize)
                }
                guard let chunk = dataOpt, !chunk.isEmpty else { break }
                if job.verifyChecksum {
                    sourceHasher.update(data: chunk)
                }
                try writer.write(contentsOf: chunk)
                await onChunkCopied(chunk.count)
            }
            try writer.synchronize()
            try writer.close()
        } catch {
            try? writer.close()
            throw error
        }

        Self.copyMetadataAttributes(from: source, attrs: attrs, to: destination)

        if job.verifyChecksum {
            await MainActor.run {
                job.state = .verifying
                self.notifyAggregateStatus()
            }
            let expectedHex = sourceHasher.finalize().map { String(format: "%02x", $0) }.joined()
            let actualHex = try computeSHA256Only(for: destination)
            guard expectedHex == actualHex else {
                try? FileManager.default.removeItem(at: destination)
                throw TransferAbortError.checksumMismatch(source.lastPathComponent)
            }
            verifiedCount += 1
            await MainActor.run {
                if !job.state.isTerminal {
                    job.state = .running
                }
            }
        }
    }

    private static func copyMetadataAttributes(from source: URL, attrs: [FileAttributeKey: Any], to destination: URL) {
        var filtered: [FileAttributeKey: Any] = [:]
        if let perms = attrs[.posixPermissions] { filtered[.posixPermissions] = perms }
        if let cDate = attrs[.creationDate] { filtered[.creationDate] = cDate }
        if let mDate = attrs[.modificationDate] { filtered[.modificationDate] = mDate }
        if !filtered.isEmpty {
            try? FileManager.default.setAttributes(filtered, ofItemAtPath: destination.path)
        }
        // Preserve Finder Color Tags if present
        if let vals = try? source.resourceValues(forKeys: [.tagNamesKey]),
           let tags = vals.tagNames, !tags.isEmpty {
            try? (destination as NSURL).setResourceValue(tags as NSArray, forKey: .tagNamesKey)
        }
    }

    private static func computeTotalBytes(for urls: [URL]) -> Int64 {
        var total: Int64 = 0
        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
                if isDir.boolValue {
                    total += calculateDirectorySize(at: url)
                } else {
                    let vals = try? url.resourceValues(forKeys: [.fileSizeKey])
                    total += Int64(vals?.fileSize ?? 0)
                }
            }
        }
        return total
    }

    private static func areOnSameVolume(_ a: URL, _ b: URL) -> Bool {
        let va = try? a.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier
        let vb = try? b.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier
        guard let idA = va, let idB = vb else { return false }
        return idA.isEqual(idB)
    }

    // MARK: Register Reversible Undo / Redo Entry for Completed Transfers

    private func registerUndoEntry(
        job: TransferJob,
        createdDestinations: [URL],
        movedPairs: [UndoMovePair],
        replacedBackups: [UndoReplacedPair]
    ) {
        guard let journal = undoJournal else { return }

        if job.kind == .move, !movedPairs.isEmpty {
            let activeMoved = movedPairs
            var activeReplaced = replacedBackups
            let label = "\(job.kind.rawValue) \(itemCount(movedPairs.count))"

            journal.record(
                title: label,
                icon: "arrowshape.turn.up.left",
                undo: {
                    // 1. Move items back to their original source paths
                    for pair in activeMoved {
                        if FileManager.default.fileExists(atPath: pair.finalDestination.path) {
                            try FileManager.default.moveItem(at: pair.finalDestination, to: pair.originalSource)
                        }
                    }
                    // 2. Restore any replaced destination files from Trash!
                    for rep in activeReplaced {
                        if FileManager.default.fileExists(atPath: rep.trashedBackupURL.path) {
                            try FileManager.default.moveItem(at: rep.trashedBackupURL, to: rep.targetURL)
                        }
                    }
                    return "Restored \(itemCount(activeMoved.count)) to original location"
                },
                redo: {
                    var updatedReplaced: [UndoReplacedPair] = []
                    for rep in activeReplaced {
                        if FileManager.default.fileExists(atPath: rep.targetURL.path) {
                            var newTrash: NSURL?
                            try FileManager.default.trashItem(at: rep.targetURL, resultingItemURL: &newTrash)
                            if let t = newTrash as URL? {
                                updatedReplaced.append(UndoReplacedPair(targetURL: rep.targetURL, trashedBackupURL: t))
                            }
                        }
                    }
                    activeReplaced = updatedReplaced
                    for pair in activeMoved {
                        try FileManager.default.moveItem(at: pair.originalSource, to: pair.finalDestination)
                    }
                    return "Re-applied \(label)"
                }
            )
        } else if !createdDestinations.isEmpty {
            var trashedCopies: [(dest: URL, trashed: URL)] = []
            var activeReplaced = replacedBackups
            let urls = createdDestinations
            let label = "\(job.kind.rawValue) \(itemCount(urls.count))"

            journal.record(
                title: label,
                icon: "doc.on.doc",
                undo: {
                    trashedCopies.removeAll()
                    for dest in urls where itemExistsIncludingBrokenSymlink(dest) {
                        var tURL: NSURL?
                        try FileManager.default.trashItem(at: dest, resultingItemURL: &tURL)
                        if let t = tURL as URL? {
                            trashedCopies.append((dest, t))
                        }
                    }
                    // Restore any replaced files from Trash!
                    for rep in activeReplaced {
                        if FileManager.default.fileExists(atPath: rep.trashedBackupURL.path) {
                            try FileManager.default.moveItem(at: rep.trashedBackupURL, to: rep.targetURL)
                        }
                    }
                    return "Undid \(label)"
                },
                redo: {
                    var updatedReplaced: [UndoReplacedPair] = []
                    for rep in activeReplaced {
                        if FileManager.default.fileExists(atPath: rep.targetURL.path) {
                            var newTrash: NSURL?
                            try FileManager.default.trashItem(at: rep.targetURL, resultingItemURL: &newTrash)
                            if let t = newTrash as URL? {
                                updatedReplaced.append(UndoReplacedPair(targetURL: rep.targetURL, trashedBackupURL: t))
                            }
                        }
                    }
                    activeReplaced = updatedReplaced
                    for entry in trashedCopies where FileManager.default.fileExists(atPath: entry.trashed.path) {
                        try FileManager.default.moveItem(at: entry.trashed, to: entry.dest)
                    }
                    return "Redid \(label)"
                }
            )
        }
    }
}

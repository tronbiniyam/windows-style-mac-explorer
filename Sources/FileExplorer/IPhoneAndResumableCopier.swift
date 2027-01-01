import AppKit
import Combine
import CryptoKit
import Foundation
import ImageCaptureCore
import SwiftUI

// MARK: - 1. Media Kind, Organization Mode & Source Abstraction

enum CopierMediaFilter: String, CaseIterable, Identifiable {
    case uncopiedOnly = "New / Incomplete Only"
    case all = "All Files"
    case videosOnly = "Videos Only (.MOV / .MP4)"
    case photosOnly = "Photos & RAW Only"

    var id: String { rawValue }
}

enum CopierFolderOrganization: String, CaseIterable, Identifiable, Codable {
    case flatOrRelative = "Keep Folder Structure"
    case yearMonthFlat = "By Month (2026-12)"
    case yearSlashMonth = "By Year / Month (2026/12)"

    var id: String { rawValue }

    func destinationDirectory(base: URL, item: PortableTransferItem) -> URL {
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month], from: item.createdDate)
        let year = String(format: "%04d", comps.year ?? 2026)
        let month = String(format: "%02d", comps.month ?? 1)

        switch self {
        case .flatOrRelative:
            if item.relativeSubdirectory.isEmpty {
                return base
            }
            return base.appendingPathComponent(item.relativeSubdirectory)
        case .yearMonthFlat:
            return base.appendingPathComponent("\(year)-\(month)")
        case .yearSlashMonth:
            return base.appendingPathComponent(year).appendingPathComponent(month)
        }
    }
}

struct PortableTransferItem: Identifiable {
    enum ItemCategory: String {
        case photo = "Photo"
        case video = "Video"
        case sidecarOrRaw = "RAW / Sidecar"
        case document = "File"
    }

    let id: String // Deterministic resume key: "<relativeDir>/<name>:<byteSize>"
    let name: String
    let relativeSubdirectory: String
    let deviceFolderLabel: String
    let byteSize: Int64
    let createdDate: Date
    let modifiedDate: Date
    let category: ItemCategory

    // Backing reader: reads exact byte range `[offset, offset + length)`
    let readChunkHandler: (_ offset: Int64, _ length: Int64) async throws -> Data
    // Optional fallback whole-file downloader for special PTP camera items
    let fallbackDownloadHandler: ((_ stagingDirectory: URL) async throws -> URL)?
    // Optional async thumbnail requester (for ICCameraFile)
    let requestThumbnailHandler: (() -> Void)?

    static func classifyCategory(filename: String) -> ItemCategory {
        let ext = (filename as NSString).pathExtension.lowercased()
        if ["mov", "mp4", "m4v", "avi", "mkv", "3gp"].contains(ext) {
            return .video
        }
        if ["dng", "cr2", "cr3", "nef", "arw", "aae"].contains(ext) {
            return .sidecarOrRaw
        }
        if ["heic", "heif", "jpg", "jpeg", "png", "gif", "webp", "tiff", "bmp"].contains(ext) {
            return .photo
        }
        return .document
    }
}

enum ResumableCopierError: LocalizedError {
    case readTimeout(String)
    case sourceUnavailable(String)
    case destinationUnavailable(String)
    case sizeMismatch(expected: Int64, actual: Int64, filename: String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case let .readTimeout(name):
            return "Connection timed out while reading \"\(name)\" (cable or drive disconnected)."
        case let .sourceUnavailable(msg):
            return msg
        case let .destinationUnavailable(msg):
            return msg
        case let .sizeMismatch(expected, actual, name):
            return "Incomplete read on \"\(name)\" (got \(actual) of \(expected) bytes)."
        case .cancelled:
            return "Transfer cancelled."
        }
    }
}

// MARK: - 2. Connected iPhone / iPad Model & Native ImageCaptureCore Browser

final class ConnectedIOSDevice: NSObject, ObservableObject, Identifiable, ICCameraDeviceDelegate {
    let camera: ICCameraDevice
    let id: String

    @Published var name: String
    @Published var isLocked: Bool
    @Published var isCatalogReady: Bool = false
    @Published var batteryLevel: Int?
    @Published var items: [PortableTransferItem] = []
    @Published var thumbnails: [String: NSImage] = [:]
    @Published var statusMessage: String = "Connecting to device..."

    var onCatalogBecameReady: ((ConnectedIOSDevice) -> Void)?

    init(camera: ICCameraDevice) {
        self.camera = camera
        let rawID = camera.uuidString ?? camera.serialNumberString ?? camera.persistentIDString ?? camera.name ?? UUID().uuidString
        self.id = rawID
        self.name = camera.name ?? "iPhone"
        self.isLocked = camera.isAccessRestrictedAppleDevice
        super.init()
        camera.delegate = self
        refreshDeviceMetadata()
        openSessionAndCatalog()
    }

    deinit {
        camera.delegate = nil
    }

    func openSessionAndCatalog() {
        refreshDeviceMetadata()
        if !camera.hasOpenSession {
            camera.requestOpenSession()
        } else {
            rebuildMediaCatalog()
        }
    }

    private func refreshDeviceMetadata() {
        name = camera.name ?? "iPhone"
        isLocked = camera.isAccessRestrictedAppleDevice
        if camera.batteryLevelAvailable && camera.batteryLevel > 0 {
            batteryLevel = camera.batteryLevel
        }
        if isLocked {
            statusMessage = "Unlock your \(name) and tap \"Trust This Computer\" to browse & copy files."
        }
    }

    func rebuildMediaCatalog() {
        refreshDeviceMetadata()
        let rawFiles = (camera.mediaFiles ?? []).compactMap { $0 as? ICCameraFile }
        let mapped: [PortableTransferItem] = rawFiles.compactMap { icFile in
            guard let filename = icFile.name, !filename.isEmpty else { return nil }
            let size = Int64(icFile.fileSize)
            let folderName = icFile.parentFolder?.name ?? "DCIM"
            let key = "\(folderName)/\(filename):\(size)"
            let created = icFile.creationDate ?? icFile.modificationDate ?? Date()
            let modified = icFile.modificationDate ?? created

            if let cgThumb = icFile.thumbnail {
                thumbnails[key] = NSImage(cgImage: cgThumb, size: NSSize(width: 64, height: 64))
            }

            return PortableTransferItem(
                id: key,
                name: filename,
                relativeSubdirectory: "",
                deviceFolderLabel: folderName,
                byteSize: size,
                createdDate: created,
                modifiedDate: modified,
                category: PortableTransferItem.classifyCategory(filename: filename),
                readChunkHandler: { [weak icFile] offset, length in
                    guard let icFile, icFile.device?.hasOpenSession == true else {
                        throw ResumableCopierError.sourceUnavailable("iPhone disconnected during transfer.")
                    }
                    return try await Self.readICCameraChunkWithTimeout(file: icFile, offset: offset, length: length)
                },
                fallbackDownloadHandler: { [weak icFile] stagingDir in
                    guard let icFile, icFile.device?.hasOpenSession == true else {
                        throw ResumableCopierError.sourceUnavailable("iPhone disconnected during transfer.")
                    }
                    return try await Self.downloadWholeICCameraFile(file: icFile, into: stagingDir)
                },
                requestThumbnailHandler: { [weak icFile] in
                    icFile?.requestThumbnail()
                }
            )
        }
        .sorted { $0.createdDate > $1.createdDate }

        items = mapped
        if !isLocked {
            statusMessage = isCatalogReady
                ? "\(itemCount(mapped.count)) ready on \(name)"
                : "Indexing \(name) (\(itemCount(mapped.count)) found)..."
        }
    }

    private static func readICCameraChunkWithTimeout(
        file: ICCameraFile,
        offset: Int64,
        length: Int64
    ) async throws -> Data {
        let filename = file.name ?? "file"
        return try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask { @MainActor in
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
                    var resumed = false
                    file.requestReadData(atOffset: off_t(offset), length: off_t(length)) { data, err in
                        guard !resumed else { return }
                        resumed = true
                        if let err {
                            cont.resume(throwing: err)
                        } else if let data {
                            cont.resume(returning: data)
                        } else {
                            cont.resume(throwing: ResumableCopierError.sourceUnavailable("No data returned for \"\(filename)\"."))
                        }
                    }
                }
            }

            group.addTask {
                try await Task.sleep(nanoseconds: 18_000_000_000) // 18s USB stall watchdog
                throw ResumableCopierError.readTimeout(filename)
            }

            let first = try await group.next()!
            group.cancelAll()
            return first
        }
    }

    private static func downloadWholeICCameraFile(file: ICCameraFile, into stagingDir: URL) async throws -> URL {
        let filename = file.name ?? "download.dat"
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<URL, Error>) in
            var resumed = false
            _ = file.requestDownload(options: [
                .downloadsDirectoryURL: stagingDir,
                .overwrite: true,
            ]) { savedFilename, err in
                guard !resumed else { return }
                resumed = true
                if let err {
                    cont.resume(throwing: err)
                } else {
                    let finalName = savedFilename ?? filename
                    cont.resume(returning: stagingDir.appendingPathComponent(finalName))
                }
            }
        }
    }

    // MARK: ICCameraDeviceDelegate

    func didRemove(_ device: ICDevice) {}

    func device(_ device: ICDevice, didOpenSessionWithError error: Error?) {
        DispatchQueue.main.async {
            self.refreshDeviceMetadata()
            if let error {
                self.statusMessage = error.localizedDescription
            } else {
                self.rebuildMediaCatalog()
            }
        }
    }

    func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {
        DispatchQueue.main.async {
            self.isCatalogReady = false
            self.statusMessage = "Session closed."
        }
    }

    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {
        DispatchQueue.main.async {
            self.isCatalogReady = true
            self.isLocked = device.isAccessRestrictedAppleDevice
            self.rebuildMediaCatalog()
            self.onCatalogBecameReady?(self)
        }
    }

    func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {
        DispatchQueue.main.async { self.rebuildMediaCatalog() }
    }

    func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {
        DispatchQueue.main.async { self.rebuildMediaCatalog() }
    }

    func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {
        DispatchQueue.main.async { self.rebuildMediaCatalog() }
    }

    func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {
        DispatchQueue.main.async { self.refreshDeviceMetadata() }
    }

    func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem, error: Error?) {
        guard let thumbnail, let file = item as? ICCameraFile, let fname = file.name else { return }
        let folderName = file.parentFolder?.name ?? "DCIM"
        let key = "\(folderName)/\(fname):\(Int64(file.fileSize))"
        let nsImg = NSImage(cgImage: thumbnail, size: NSSize(width: 64, height: 64))
        DispatchQueue.main.async {
            self.thumbnails[key] = nsImg
        }
    }

    func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem, error: Error?) {}

    func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {}

    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {
        DispatchQueue.main.async {
            self.isLocked = true
            self.statusMessage = "Device locked. Unlock \(self.name) to access files."
        }
    }

    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {
        DispatchQueue.main.async {
            self.isLocked = false
            self.statusMessage = "Unlocked! Loading files from \(self.name)..."
            self.openSessionAndCatalog()
        }
    }
}

// MARK: - 3. Global USB iPhone / iPad Browser + Resumable Storage Copier Coordinator

struct SavedResumeManifest: Codable, Identifiable, Equatable {
    enum SourceKind: String, Codable {
        case iOSDevice
        case localOrExternalFolder
    }

    var id: String
    var sourceKind: SourceKind
    var sourceIdentifier: String // iOS Device UUID/name or source folder path
    var sourceDisplayName: String
    var destinationPath: String
    var organization: CopierFolderOrganization
    var totalFiles: Int
    var completedFileIDs: Set<String>
    var totalBytes: Int64
    var updatedAt: Date
}

final class ResumableDeviceCopierManager: NSObject, ObservableObject, ICDeviceBrowserDelegate {
    enum RunState: Equatable {
        case idle
        case scanning
        case copying
        case paused
        case interrupted(String) // Auto-resumable when cable / storage reconnects!
        case completed(copied: Int, skippedExisting: Int, resumedPartial: Int)
    }

    private var deviceBrowser: ICDeviceBrowser?
    private var cancellables = Set<AnyCancellable>()

    @Published var connectedDevices: [ConnectedIOSDevice] = []
    @Published var selectedSourceModeIsFolder: Bool = false
    @Published var selectedDeviceID: String?
    @Published var customSourceFolder: URL?
    @Published var folderCatalogItems: [PortableTransferItem] = []

    @Published var destinationFolder: URL
    @Published var mediaFilter: CopierMediaFilter = .uncopiedOnly
    @Published var organization: CopierFolderOrganization = .flatOrRelative
    @Published var autoResumeOnReconnect: Bool = true
    @Published var verifyExactSizeAndFlush: Bool = true
    @Published var selectedItemIDs: Set<String> = []
    @Published var searchQuery: String = ""

    // Active Transfer Progress & Live Throughput
    @Published var runState: RunState = .idle
    @Published var currentFileName: String = ""
    @Published var currentFileProgress: Double = 0
    @Published var currentFileResumedOffset: Int64 = 0
    @Published var filesProcessed: Int = 0
    @Published var filesTotal: Int = 0
    @Published var skippedAlreadyCopied: Int = 0
    @Published var resumedPartialFiles: Int = 0
    @Published var bytesCopiedTotal: Int64 = 0
    @Published var bytesTargetTotal: Int64 = 0
    @Published var currentSpeedMBps: Double = 0
    @Published var peakSpeedMBps: Double = 0
    @Published var speedHistoryMBps: [Double] = Array(repeating: 0, count: 32)
    @Published var savedManifest: SavedResumeManifest?

    private var activeGate = TransferControlGate()
    private var activeTask: Task<Void, Never>?
    private let chunkSize: Int64 = 2 * 1024 * 1024 // 2 MB resumable chunks
    private let partSuffix = ".explorer.part"
    private let manifestFilename = ".explorer-copy-resume.json"

    /// Custom items provider hook (used by unit tests to simulate iPhone USB cable drops & reconnects deterministically!)
    var simulatedSourceProvider: (() -> (id: String, name: String, items: [PortableTransferItem])?)?

    override init() {
        let defaultDest = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures")
            .appendingPathComponent("iPhone Transfers")
        self.destinationFolder = defaultDest
        super.init()

        loadExistingManifestIfPresent(in: defaultDest)

        // Watch external SSD / USB drive mounts so interrupted transfers to external storage auto-resume on remount!
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didMountNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.attemptAutoResumeIfWaiting()
            }
            .store(in: &cancellables)
    }

    deinit {
        activeTask?.cancel()
        if let browser = deviceBrowser {
            browser.delegate = nil
            if browser.isBrowsing {
                browser.stop()
            }
        }
    }

    func startDeviceBrowser() {
        guard deviceBrowser == nil else { return }
        let browser = ICDeviceBrowser()
        browser.delegate = self
        if let mask = ICDeviceTypeMask(
            rawValue: ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue
        ) {
            browser.browsedDeviceTypeMask = mask
        }
        self.deviceBrowser = browser
        browser.start()
    }

    // MARK: ICDeviceBrowserDelegate

    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        guard let camera = device as? ICCameraDevice else { return }
        DispatchQueue.main.async {
            if self.connectedDevices.contains(where: { $0.camera == camera }) { return }
            let wrapper = ConnectedIOSDevice(camera: camera)
            wrapper.objectWillChange
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &self.cancellables)
            wrapper.onCatalogBecameReady = { [weak self] dev in
                guard let self else { return }
                if self.selectedDeviceID == nil {
                    self.selectedDeviceID = dev.id
                }
                self.attemptAutoResumeIfWaiting()
            }
            self.connectedDevices.append(wrapper)
            if self.selectedDeviceID == nil {
                self.selectedDeviceID = wrapper.id
                self.selectedSourceModeIsFolder = false
            }
        }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        DispatchQueue.main.async {
            self.connectedDevices.removeAll { $0.camera == device }
            if let sel = self.selectedDeviceID, !self.connectedDevices.contains(where: { $0.id == sel }) {
                self.selectedDeviceID = self.connectedDevices.first?.id
            }
        }
    }

    // MARK: Source Items & Smart "Already Copied / Partial .part" Status Inspection

    var activeDevice: ConnectedIOSDevice? {
        if let sel = selectedDeviceID, let match = connectedDevices.first(where: { $0.id == sel }) {
            return match
        }
        return connectedDevices.first
    }

    var allSourceItems: [PortableTransferItem] {
        if let sim = simulatedSourceProvider?() {
            return sim.items
        }
        if selectedSourceModeIsFolder {
            return folderCatalogItems
        }
        return activeDevice?.items ?? []
    }

    enum ItemDestinationState: Equatable {
        case notCopied
        case partialBytes(Int64)
        case completedOnDisk
    }

    func destinationState(for item: PortableTransferItem) -> ItemDestinationState {
        let targetDir = organization.destinationDirectory(base: destinationFolder, item: item)
        let finalURL = targetDir.appendingPathComponent(item.name)
        if let attrs = try? FileManager.default.attributesOfItem(atPath: finalURL.path),
           let diskSize = (attrs[.size] as? NSNumber)?.int64Value,
           diskSize == item.byteSize {
            return .completedOnDisk
        }
        let partURL = targetDir.appendingPathComponent(item.name + partSuffix)
        if let partAttrs = try? FileManager.default.attributesOfItem(atPath: partURL.path),
           let partSize = (partAttrs[.size] as? NSNumber)?.int64Value,
           partSize > 0 {
            return .partialBytes(min(partSize, item.byteSize))
        }
        return .notCopied
    }

    var filteredSourceItems: [PortableTransferItem] {
        allSourceItems.filter { item in
            if !searchQuery.isEmpty && !item.name.localizedCaseInsensitiveContains(searchQuery) {
                return false
            }
            switch mediaFilter {
            case .all:
                return true
            case .uncopiedOnly:
                return destinationState(for: item) != .completedOnDisk
            case .videosOnly:
                return item.category == .video
            case .photosOnly:
                return item.category == .photo || item.category == .sidecarOrRaw
            }
        }
    }

    // MARK: Folder Source Scanning (For Folder / Drive -> Another Storage Resumable Copy!)

    func setCustomSourceFolder(_ folder: URL) {
        customSourceFolder = folder
        selectedSourceModeIsFolder = true
        scanCustomSourceFolder(folder)
    }

    func scanCustomSourceFolder(_ folder: URL) {
        runState = .scanning
        let rootPath = folder.standardizedFileURL.path
        let rootPrefix = rootPath.hasSuffix("/") ? rootPath : (rootPath + "/")

        Task.detached(priority: .userInitiated) { [weak self] in
            var discovered: [PortableTransferItem] = []
            let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey]
            if let enumerator = FileManager.default.enumerator(
                at: folder,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) {
                for case let fileURL as URL in enumerator {
                    guard let vals = try? fileURL.resourceValues(forKeys: Set(keys)),
                          vals.isRegularFile == true else { continue }
                    let std = fileURL.standardizedFileURL.path
                    let relPath: String
                    if std.hasPrefix(rootPrefix) {
                        let sub = String(std.dropFirst(rootPrefix.count))
                        let dirPart = (sub as NSString).deletingLastPathComponent
                        relPath = dirPart == "." ? "" : dirPart
                    } else {
                        relPath = ""
                    }
                    let size = Int64(vals.fileSize ?? 0)
                    let name = fileURL.lastPathComponent
                    let created = vals.creationDate ?? vals.contentModificationDate ?? Date()
                    let modified = vals.contentModificationDate ?? created
                    let key = "\(relPath)/\(name):\(size)"

                    discovered.append(
                        PortableTransferItem(
                            id: key,
                            name: name,
                            relativeSubdirectory: relPath,
                            deviceFolderLabel: relPath.isEmpty ? folder.lastPathComponent : relPath,
                            byteSize: size,
                            createdDate: created,
                            modifiedDate: modified,
                            category: PortableTransferItem.classifyCategory(filename: name),
                            readChunkHandler: { offset, length in
                                guard FileManager.default.fileExists(atPath: fileURL.path) else {
                                    throw ResumableCopierError.sourceUnavailable("Source drive or folder disconnected: \(fileURL.lastPathComponent)")
                                }
                                let handle = try FileHandle(forReadingFrom: fileURL)
                                defer { try? handle.close() }
                                if offset > 0 {
                                    try handle.seek(toOffset: UInt64(offset))
                                }
                                return (try handle.read(upToCount: Int(length))) ?? Data()
                            },
                            fallbackDownloadHandler: nil,
                            requestThumbnailHandler: nil
                        )
                    )
                }
            }

            let finalItems = discovered
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.folderCatalogItems = finalItems
                if self.runState == .scanning {
                    self.runState = .idle
                }
                self.attemptAutoResumeIfWaiting()
            }
        }
    }

    func setDestinationFolder(_ url: URL) {
        destinationFolder = url
        loadExistingManifestIfPresent(in: url)
    }

    // MARK: Persistent Session Manifest (Survives App Quit, Cable Unplug & Reboot)

    private func manifestURL(in folder: URL) -> URL {
        folder.appendingPathComponent(manifestFilename)
    }

    func loadExistingManifestIfPresent(in folder: URL) {
        let mURL = manifestURL(in: folder)
        if let data = try? Data(contentsOf: mURL),
           let decoded = try? JSONDecoder().decode(SavedResumeManifest.self, from: data) {
            savedManifest = decoded
        } else {
            savedManifest = nil
        }
    }

    private func saveManifest(_ manifest: SavedResumeManifest, in folder: URL) {
        savedManifest = manifest
        if let data = try? JSONEncoder().encode(manifest) {
            try? data.write(to: manifestURL(in: folder), options: .atomic)
        }
    }

    private func removeManifest(in folder: URL) {
        savedManifest = nil
        try? FileManager.default.removeItem(at: manifestURL(in: folder))
    }

    // MARK: Start, Pause, Resume, Auto-Resume & Cancel

    var overallProgressFraction: Double {
        if bytesTargetTotal > 0 {
            return min(1.0, max(0.0, Double(bytesCopiedTotal) / Double(bytesTargetTotal)))
        }
        guard filesTotal > 0 else { return 0 }
        return min(1.0, Double(filesProcessed) / Double(filesTotal))
    }

    var etaText: String? {
        guard runState == .copying, currentSpeedMBps > 0.05, bytesTargetTotal > bytesCopiedTotal else { return nil }
        let remMB = Double(bytesTargetTotal - bytesCopiedTotal) / (1024.0 * 1024.0)
        let secs = Int(ceil(remMB / currentSpeedMBps))
        if secs < 60 { return "~\(max(1, secs))s remaining" }
        return "~\(secs / 60)m \(secs % 60)s remaining"
    }

    func startOrResumeCopy(onlySelected: Bool = false) {
        if runState == .paused {
            togglePause()
            return
        }
        guard runState != .copying else { return }

        let pool = onlySelected && !selectedItemIDs.isEmpty
            ? allSourceItems.filter { selectedItemIDs.contains($0.id) }
            : (mediaFilter == .all ? allSourceItems : filteredSourceItems)

        // When resuming after interruption, include allSourceItems so total progress reflects full batch accurately
        let itemsToCopy = pool.isEmpty ? allSourceItems : pool
        guard !itemsToCopy.isEmpty else { return }

        let srcKind: SavedResumeManifest.SourceKind = selectedSourceModeIsFolder ? .localOrExternalFolder : .iOSDevice
        let srcID: String
        let srcName: String
        if let sim = simulatedSourceProvider?() {
            srcID = sim.id
            srcName = sim.name
        } else if selectedSourceModeIsFolder, let folder = customSourceFolder {
            srcID = folder.path
            srcName = folder.lastPathComponent
        } else if let dev = activeDevice {
            srcID = dev.id
            srcName = dev.name
        } else {
            return
        }

        activeTask?.cancel()
        let gate = TransferControlGate()
        self.activeGate = gate

        let destRoot = destinationFolder
        let orgMode = organization
        let chunkBytes = chunkSize

        runState = .copying
        filesProcessed = 0
        filesTotal = itemsToCopy.count
        skippedAlreadyCopied = 0
        resumedPartialFiles = 0
        bytesTargetTotal = max(1, itemsToCopy.map(\.byteSize).reduce(0, +))
        bytesCopiedTotal = 0
        currentSpeedMBps = 0

        activeTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            await self.executeResumableBatch(
                items: itemsToCopy,
                destinationRoot: destRoot,
                organization: orgMode,
                sourceKind: srcKind,
                sourceID: srcID,
                sourceName: srcName,
                chunkBytes: chunkBytes,
                gate: gate
            )
        }
    }

    func togglePause() {
        if runState == .copying {
            runState = .paused
            currentSpeedMBps = 0
            let gate = activeGate
            Task { await gate.setPaused(true) }
        } else if runState == .paused {
            runState = .copying
            let gate = activeGate
            Task { await gate.setPaused(false) }
        }
    }

    func cancelAndKeepCompleted(discardCurrentPartFile: Bool = false) {
        let gate = activeGate
        Task { await gate.cancel() }
        activeTask?.cancel()
        currentSpeedMBps = 0
        runState = .idle
        if discardCurrentPartFile {
            removeManifest(in: destinationFolder)
        }
    }

    func attemptAutoResumeIfWaiting() {
        guard autoResumeOnReconnect else { return }
        guard case .interrupted = runState else { return }

        // Check destination volume is reachable
        let destParent = destinationFolder.deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: destinationFolder.path) ||
              FileManager.default.fileExists(atPath: destParent.path) else {
            return
        }

        // Check source is reachable again
        if simulatedSourceProvider?() != nil {
            startOrResumeCopy()
            return
        }
        if selectedSourceModeIsFolder {
            if let src = customSourceFolder, FileManager.default.fileExists(atPath: src.path) {
                startOrResumeCopy()
            }
        } else if let dev = activeDevice, !dev.isLocked, !dev.items.isEmpty {
            startOrResumeCopy()
        }
    }

    // MARK: Core Byte-Offset Resumable Batch Worker

    private func executeResumableBatch(
        items: [PortableTransferItem],
        destinationRoot: URL,
        organization: CopierFolderOrganization,
        sourceKind: SavedResumeManifest.SourceKind,
        sourceID: String,
        sourceName: String,
        chunkBytes: Int64,
        gate: TransferControlGate
    ) async {
        do {
            try FileManager.default.createDirectory(at: destinationRoot, withIntermediateDirectories: true)
        } catch {
            await MainActor.run {
                self.runState = .interrupted("Destination storage unavailable (\(error.localizedDescription)). Plug in drive and click Resume.")
            }
            return
        }

        var completedIDs = Set<String>()
        var newlyCopiedCount = 0
        var skippedCount = 0
        var resumedCount = 0

        var windowBytes: Int64 = 0
        var lastSampleTime = ProcessInfo.processInfo.systemUptime

        var manifest = SavedResumeManifest(
            id: "\(sourceID)->\(destinationRoot.path)",
            sourceKind: sourceKind,
            sourceIdentifier: sourceID,
            sourceDisplayName: sourceName,
            destinationPath: destinationRoot.path,
            organization: organization,
            totalFiles: items.count,
            completedFileIDs: [],
            totalBytes: max(1, items.map(\.byteSize).reduce(0, +)),
            updatedAt: Date()
        )

        for (idx, item) in items.enumerated() {
            guard await gate.waitIfPaused(), !Task.isCancelled else {
                await MainActor.run { self.currentSpeedMBps = 0 }
                return
            }

            let targetDir = organization.destinationDirectory(base: destinationRoot, item: item)
            let finalURL = targetDir.appendingPathComponent(item.name)
            let partURL = targetDir.appendingPathComponent(item.name + partSuffix)

            // 1. Check if file was ALREADY completely copied in an earlier run -> Instant 0ms Skip!
            if let attrs = try? FileManager.default.attributesOfItem(atPath: finalURL.path),
               let existingSize = (attrs[.size] as? NSNumber)?.int64Value,
               existingSize == item.byteSize {
                skippedCount += 1
                completedIDs.insert(item.id)
                let skippedSnap = skippedCount
                await MainActor.run {
                    self.skippedAlreadyCopied = skippedSnap
                    self.filesProcessed = idx + 1
                    self.bytesCopiedTotal = min(self.bytesTargetTotal, self.bytesCopiedTotal + item.byteSize)
                }
                continue
            }

            do {
                try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
            } catch {
                await transitionToInterrupted(
                    reason: "Destination drive disconnected while creating folder \"\(targetDir.lastPathComponent)\". Reconnect storage to resume."
                )
                return
            }

            // 2. Inspect existing `.explorer.part` partial file for exact mid-file byte-offset resume!
            var resumeOffset: Int64 = 0
            if let partAttrs = try? FileManager.default.attributesOfItem(atPath: partURL.path),
               let existingPartBytes = (partAttrs[.size] as? NSNumber)?.int64Value {
                if existingPartBytes > 0 && existingPartBytes <= item.byteSize {
                    resumeOffset = existingPartBytes
                    resumedCount += 1
                } else if existingPartBytes > item.byteSize {
                    try? FileManager.default.removeItem(at: partURL)
                }
            } else {
                FileManager.default.createFile(atPath: partURL.path, contents: nil)
            }

            let startOffsetSnap = resumeOffset
            let resumedSnap = resumedCount
            await MainActor.run {
                self.currentFileName = item.name
                self.currentFileResumedOffset = startOffsetSnap
                self.resumedPartialFiles = resumedSnap
                self.currentFileProgress = item.byteSize > 0 ? Double(startOffsetSnap) / Double(item.byteSize) : 0
                if startOffsetSnap > 0 {
                    self.bytesCopiedTotal = min(self.bytesTargetTotal, self.bytesCopiedTotal + startOffsetSnap)
                }
            }

            // 3. Stream remaining bytes `[resumeOffset ..< item.byteSize]` into `.explorer.part`
            do {
                if item.byteSize == 0 {
                    FileManager.default.createFile(atPath: partURL.path, contents: Data())
                } else if resumeOffset < item.byteSize {
                    if !FileManager.default.fileExists(atPath: partURL.path) {
                        FileManager.default.createFile(atPath: partURL.path, contents: nil)
                    }
                    let writer = try FileHandle(forWritingTo: partURL)
                    var offset = resumeOffset
                    if offset > 0 {
                        try writer.seekToEnd()
                    }
                    var bytesSinceSync: Int64 = 0

                    do {
                        while offset < item.byteSize {
                            guard await gate.waitIfPaused(), !Task.isCancelled else {
                                try? writer.synchronize()
                                try? writer.close()
                                return
                            }

                            let reqLen = min(chunkBytes, item.byteSize - offset)
                            let chunkData = try await item.readChunkHandler(offset, reqLen)
                            if chunkData.isEmpty {
                                throw ResumableCopierError.sourceUnavailable("Device stopped sending data for \"\(item.name)\" at \(offset.formatted(.byteCount(style: .file))).")
                            }

                            try writer.write(contentsOf: chunkData)
                            let written = Int64(chunkData.count)
                            offset += written
                            bytesSinceSync += written

                            // Flush every 8 MB so even a sudden power loss or drive yank keeps `.part` valid on disk!
                            if bytesSinceSync >= 8 * 1024 * 1024 {
                                try writer.synchronize()
                                bytesSinceSync = 0
                            }

                            // Update live MB/s throughput graph & progress bars
                            windowBytes += written
                            let now = ProcessInfo.processInfo.systemUptime
                            let elapsed = now - lastSampleTime
                            let fileProg = Double(offset) / Double(max(1, item.byteSize))

                            if elapsed >= 0.14 {
                                let mbps = (Double(windowBytes) / (1024.0 * 1024.0)) / elapsed
                                windowBytes = 0
                                lastSampleTime = now
                                await MainActor.run {
                                    self.currentFileProgress = fileProg
                                    self.bytesCopiedTotal = min(self.bytesTargetTotal, self.bytesCopiedTotal + written)
                                    self.recordSpeedSample(mbps)
                                }
                            } else {
                                await MainActor.run {
                                    self.currentFileProgress = fileProg
                                    self.bytesCopiedTotal = min(self.bytesTargetTotal, self.bytesCopiedTotal + written)
                                }
                            }
                        }

                        try writer.synchronize()
                        try writer.close()
                    } catch {
                        try? writer.synchronize()
                        try? writer.close()

                        // If offset == 0 and special PTP item has fallback whole-file downloader, try fallback once
                        if offset == 0, let fallback = item.fallbackDownloadHandler {
                            let downloadedTemp = try await fallback(targetDir)
                            if downloadedTemp.path != partURL.path {
                                try? FileManager.default.removeItem(at: partURL)
                                try FileManager.default.moveItem(at: downloadedTemp, to: partURL)
                            }
                        } else {
                            throw error
                        }
                    }
                }

                // 4. Verify exact byte count on `.explorer.part` before promoting to final filename!
                let verifyAttrs = try FileManager.default.attributesOfItem(atPath: partURL.path)
                let finalPartBytes = (verifyAttrs[.size] as? NSNumber)?.int64Value ?? -1
                guard finalPartBytes == item.byteSize else {
                    throw ResumableCopierError.sizeMismatch(expected: item.byteSize, actual: finalPartBytes, filename: item.name)
                }

                // Promote `filename.explorer.part` -> `filename` atomically and preserve iPhone photo/video timestamps!
                if FileManager.default.fileExists(atPath: finalURL.path) {
                    try FileManager.default.removeItem(at: finalURL)
                }
                try FileManager.default.moveItem(at: partURL, to: finalURL)
                try? FileManager.default.setAttributes([
                    .creationDate: item.createdDate,
                    .modificationDate: item.modifiedDate,
                ], ofItemAtPath: finalURL.path)

                newlyCopiedCount += 1
                completedIDs.insert(item.id)
                manifest.completedFileIDs = completedIDs
                manifest.updatedAt = Date()

                let manifestSnap = manifest
                await MainActor.run {
                    self.filesProcessed = idx + 1
                    self.currentFileProgress = 1.0
                    self.saveManifest(manifestSnap, in: destinationRoot)
                }
            } catch {
                // DO NOT DELETE `.explorer.part`! Transition cleanly to `.interrupted` so Resume picks up at exact offset!
                manifest.completedFileIDs = completedIDs
                manifest.updatedAt = Date()
                let manifestSnap = manifest
                let savedPartBytes = ((try? FileManager.default.attributesOfItem(atPath: partURL.path)[.size] as? NSNumber)?.int64Value) ?? 0
                let savedLabel = savedPartBytes > 0 ? " (\(savedPartBytes.formatted(.byteCount(style: .file))) saved in .part)" : ""
                await MainActor.run {
                    self.saveManifest(manifestSnap, in: destinationRoot)
                }
                await transitionToInterrupted(
                    reason: "Stopped on \"\(item.name)\"\(savedLabel): \(error.localizedDescription). Reconnect iPhone/drive or click Resume."
                )
                return
            }
        }

        // Batch 100% Complete — clean up resume manifest!
        let finalCopied = newlyCopiedCount
        let finalSkipped = skippedCount
        let finalResumed = resumedCount
        await MainActor.run {
            self.currentSpeedMBps = 0
            self.bytesCopiedTotal = self.bytesTargetTotal
            self.removeManifest(in: destinationRoot)
            self.runState = .completed(copied: finalCopied, skippedExisting: finalSkipped, resumedPartial: finalResumed)
        }
    }

    private func transitionToInterrupted(reason: String) async {
        await MainActor.run {
            self.currentSpeedMBps = 0
            self.runState = .interrupted(reason)
        }
    }

    @MainActor
    private func recordSpeedSample(_ mbps: Double) {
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

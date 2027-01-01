import AppKit
import Combine
import CryptoKit
import Darwin
import Foundation
import ImageCaptureCore
import SwiftUI

// MARK: - 1. Media Kind, Organization Mode & Source Abstraction

enum CopierMediaFilter: String, CaseIterable, Identifiable {
    case all = "All Files"
    case uncopiedOnly = "New / Incomplete Only"
    case videosOnly = "Videos Only (.MOV / .MP4)"
    case photosOnly = "Photos & RAW Only"
    case audioAndDocsOnly = "Voice Memos & Files"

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
        case audio = "Audio"
        case document = "File"
    }

    let id: String // Deterministic resume key: "<folder>/<name>:<byteSize>"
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
    // Optional async thumbnail requester (for PTP cameras)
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
        if ["m4a", "mp3", "wav", "aac", "caf", "flac", "aiff"].contains(ext) {
            return .audio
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

// MARK: - 2. Native Apple MobileDevice.framework Direct USB AFC Bridge (usbmuxd)
// Bypasses slow ptpcamerad ImageCaptureCore stalls on 10,000+ item iPhones — scans 14,000+ files in ~2.5s
// and supports direct POSIX `AFCFileRefSeek` byte-offset resume at full USB throughput!

final class MobileDeviceAFCBridge {
    static let shared = MobileDeviceAFCBridge()

    typealias NotifyCallback = @convention(c) (UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void
    typealias SubscribeFn = @convention(c) (NotifyCallback, UInt32, UInt32, UnsafeMutableRawPointer?, UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32
    typealias UnsubscribeFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    typealias RetainFn = @convention(c) (UnsafeMutableRawPointer) -> Void
    typealias ReleaseFn = @convention(c) (UnsafeMutableRawPointer) -> Void
    typealias CopyIDFn = @convention(c) (UnsafeMutableRawPointer) -> Unmanaged<CFString>?
    typealias CopyValueFn = @convention(c) (UnsafeMutableRawPointer, CFString?, CFString?) -> Unmanaged<CFTypeRef>?
    typealias ConnectFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    typealias DisconnectFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    typealias IsPairedFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    typealias PairFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    typealias ValidatePairingFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    typealias StartSessionFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    typealias StopSessionFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    typealias SecureStartServiceFn = @convention(c) (UnsafeMutableRawPointer, CFString, CFDictionary?, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
    typealias GetSocketFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    typealias InvalidateSvcFn = @convention(c) (UnsafeMutableRawPointer) -> Int32

    typealias AFCOpenFn = @convention(c) (Int32, UInt32, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
    typealias AFCCloseFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    typealias AFCDirOpenFn = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
    typealias AFCDirReadFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32
    typealias AFCDirCloseFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> Int32
    typealias AFCFileInfoOpenFn = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
    typealias AFCKeyValueReadFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32
    typealias AFCKeyValueCloseFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    typealias AFCFileRefOpenFn = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>, UInt64, UnsafeMutablePointer<UInt64>) -> Int32
    typealias AFCFileRefSeekFn = @convention(c) (UnsafeMutableRawPointer, UInt64, Int64, Int32) -> Int32
    typealias AFCFileRefReadFn = @convention(c) (UnsafeMutableRawPointer, UInt64, UnsafeMutableRawPointer, UnsafeMutablePointer<Int>) -> Int32
    typealias AFCFileRefCloseFn = @convention(c) (UnsafeMutableRawPointer, UInt64) -> Int32

    let isAvailable: Bool
    private var dylib: UnsafeMutableRawPointer?

    private(set) var subscribe: SubscribeFn!
    private(set) var unsubscribe: UnsubscribeFn!
    private(set) var retainDevice: RetainFn!
    private(set) var releaseDevice: ReleaseFn!
    private(set) var copyDeviceID: CopyIDFn!
    private(set) var copyValue: CopyValueFn!
    private(set) var connect: ConnectFn!
    private(set) var disconnect: DisconnectFn!
    private(set) var isPaired: IsPairedFn!
    private(set) var pair: PairFn!
    private(set) var validatePairing: ValidatePairingFn!
    private(set) var startSession: StartSessionFn!
    private(set) var stopSession: StopSessionFn!
    private(set) var secureStartService: SecureStartServiceFn!
    private(set) var getSocket: GetSocketFn!
    private(set) var invalidateService: InvalidateSvcFn!

    private(set) var afcOpen: AFCOpenFn!
    private(set) var afcClose: AFCCloseFn!
    private(set) var afcDirOpen: AFCDirOpenFn!
    private(set) var afcDirRead: AFCDirReadFn!
    private(set) var afcDirClose: AFCDirCloseFn!
    private(set) var afcFileInfoOpen: AFCFileInfoOpenFn!
    private(set) var afcKeyValueRead: AFCKeyValueReadFn!
    private(set) var afcKeyValueClose: AFCKeyValueCloseFn!
    private(set) var afcFileRefOpen: AFCFileRefOpenFn!
    private(set) var afcFileRefSeek: AFCFileRefSeekFn!
    private(set) var afcFileRefRead: AFCFileRefReadFn!
    private(set) var afcFileRefClose: AFCFileRefCloseFn!

    private init() {
        guard let h = dlopen("/System/Library/PrivateFrameworks/MobileDevice.framework/MobileDevice", RTLD_NOW) else {
            self.isAvailable = false
            return
        }
        self.dylib = h

        func load<T>(_ name: String) -> T? {
            guard let ptr = dlsym(h, name) else { return nil }
            return unsafeBitCast(ptr, to: T.self)
        }

        guard let subscribe: SubscribeFn = load("AMDeviceNotificationSubscribe"),
              let unsubscribe: UnsubscribeFn = load("AMDeviceNotificationUnsubscribe"),
              let retainDevice: RetainFn = load("AMDeviceRetain"),
              let releaseDevice: ReleaseFn = load("AMDeviceRelease"),
              let copyDeviceID: CopyIDFn = load("AMDeviceCopyDeviceIdentifier"),
              let copyValue: CopyValueFn = load("AMDeviceCopyValue"),
              let connect: ConnectFn = load("AMDeviceConnect"),
              let disconnect: DisconnectFn = load("AMDeviceDisconnect"),
              let isPaired: IsPairedFn = load("AMDeviceIsPaired"),
              let pair: PairFn = load("AMDevicePair"),
              let validatePairing: ValidatePairingFn = load("AMDeviceValidatePairing"),
              let startSession: StartSessionFn = load("AMDeviceStartSession"),
              let stopSession: StopSessionFn = load("AMDeviceStopSession"),
              let secureStartService: SecureStartServiceFn = load("AMDeviceSecureStartService"),
              let getSocket: GetSocketFn = load("AMDServiceConnectionGetSocket"),
              let invalidateService: InvalidateSvcFn = load("AMDServiceConnectionInvalidate"),
              let afcOpen: AFCOpenFn = load("AFCConnectionOpen"),
              let afcClose: AFCCloseFn = load("AFCConnectionClose"),
              let afcDirOpen: AFCDirOpenFn = load("AFCDirectoryOpen"),
              let afcDirRead: AFCDirReadFn = load("AFCDirectoryRead"),
              let afcDirClose: AFCDirCloseFn = load("AFCDirectoryClose"),
              let afcFileInfoOpen: AFCFileInfoOpenFn = load("AFCFileInfoOpen"),
              let afcKeyValueRead: AFCKeyValueReadFn = load("AFCKeyValueRead"),
              let afcKeyValueClose: AFCKeyValueCloseFn = load("AFCKeyValueClose"),
              let afcFileRefOpen: AFCFileRefOpenFn = load("AFCFileRefOpen"),
              let afcFileRefSeek: AFCFileRefSeekFn = load("AFCFileRefSeek"),
              let afcFileRefRead: AFCFileRefReadFn = load("AFCFileRefRead"),
              let afcFileRefClose: AFCFileRefCloseFn = load("AFCFileRefClose")
        else {
            self.isAvailable = false
            return
        }

        self.subscribe = subscribe
        self.unsubscribe = unsubscribe
        self.retainDevice = retainDevice
        self.releaseDevice = releaseDevice
        self.copyDeviceID = copyDeviceID
        self.copyValue = copyValue
        self.connect = connect
        self.disconnect = disconnect
        self.isPaired = isPaired
        self.pair = pair
        self.validatePairing = validatePairing
        self.startSession = startSession
        self.stopSession = stopSession
        self.secureStartService = secureStartService
        self.getSocket = getSocket
        self.invalidateService = invalidateService
        self.afcOpen = afcOpen
        self.afcClose = afcClose
        self.afcDirOpen = afcDirOpen
        self.afcDirRead = afcDirRead
        self.afcDirClose = afcDirClose
        self.afcFileInfoOpen = afcFileInfoOpen
        self.afcKeyValueRead = afcKeyValueRead
        self.afcKeyValueClose = afcKeyValueClose
        self.afcFileRefOpen = afcFileRefOpen
        self.afcFileRefSeek = afcFileRefSeek
        self.afcFileRefRead = afcFileRefRead
        self.afcFileRefClose = afcFileRefClose
        self.isAvailable = true
    }

    struct AFCChannel {
        let serviceConn: UnsafeMutableRawPointer
        let afcConn: UnsafeMutableRawPointer

        func close(using bridge: MobileDeviceAFCBridge) {
            _ = bridge.afcClose(afcConn)
            _ = bridge.invalidateService(serviceConn)
            Unmanaged<AnyObject>.fromOpaque(serviceConn).release()
        }
    }

    func listDirectory(afc: UnsafeMutableRawPointer, path: String) -> [String] {
        var dir: UnsafeMutableRawPointer?
        guard afcDirOpen(afc, path, &dir) == 0, let dir else { return [] }
        defer { _ = afcDirClose(afc, dir) }

        var entries: [String] = []
        var entPtr: UnsafeMutablePointer<CChar>?
        while afcDirRead(afc, dir, &entPtr) == 0, let cStr = entPtr {
            let name = String(cString: cStr)
            if name != "." && name != ".." {
                entries.append(name)
            }
        }
        return entries
    }

    struct AFCStat {
        var isRegularFile: Bool = false
        var isDirectory: Bool = false
        var byteSize: Int64 = 0
        var createdDate: Date = Date()
        var modifiedDate: Date = Date()
    }

    func statPath(afc: UnsafeMutableRawPointer, path: String) -> AFCStat? {
        var kv: UnsafeMutableRawPointer?
        guard afcFileInfoOpen(afc, path, &kv) == 0, let kv else { return nil }
        defer { _ = afcKeyValueClose(kv) }

        var stat = AFCStat()
        var hasBirth = false
        var kPtr: UnsafeMutablePointer<CChar>?
        var vPtr: UnsafeMutablePointer<CChar>?
        while afcKeyValueRead(kv, &kPtr, &vPtr) == 0, let kp = kPtr, let vp = vPtr {
            if strcmp(kp, "st_ifmt") == 0 {
                if strcmp(vp, "S_IFREG") == 0 {
                    stat.isRegularFile = true
                } else if strcmp(vp, "S_IFDIR") == 0 {
                    stat.isDirectory = true
                }
            } else if strcmp(kp, "st_size") == 0 {
                stat.byteSize = atoll(vp)
            } else if strcmp(kp, "st_birthtime") == 0 {
                let ns = atoll(vp)
                if ns > 0 {
                    stat.createdDate = Date(timeIntervalSince1970: Double(ns) / 1_000_000_000.0)
                    hasBirth = true
                }
            } else if strcmp(kp, "st_mtime") == 0 {
                let ns = atoll(vp)
                if ns > 0 {
                    stat.modifiedDate = Date(timeIntervalSince1970: Double(ns) / 1_000_000_000.0)
                }
            }
        }
        if !hasBirth {
            stat.createdDate = stat.modifiedDate
        }
        return stat
    }
}

// MARK: - Persistent High-Speed Streaming USB AFC File Reader (Cached FileRef + Direct Seek!)

final class AFCStreamingReader {
    private let bridge = MobileDeviceAFCBridge.shared
    private let amDevice: UnsafeMutableRawPointer
    private let ioQueue = DispatchQueue(label: "io.explorer.iphone.afc-stream", qos: .userInitiated)

    private var activeChannel: MobileDeviceAFCBridge.AFCChannel?
    private var openFilePath: String?
    private var openFileRef: UInt64 = 0
    private var openFileCursor: Int64 = 0
    private var isInvalidated: Bool = false

    init(amDevice: UnsafeMutableRawPointer) {
        bridge.retainDevice(amDevice)
        self.amDevice = amDevice
    }

    deinit {
        let ch = activeChannel
        let ref = openFileRef
        let hasRef = (openFilePath != nil)
        let dev = amDevice
        let b = bridge
        if let ch {
            if hasRef { _ = b.afcFileRefClose(ch.afcConn, ref) }
            ch.close(using: b)
        }
        b.releaseDevice(dev)
    }

    func invalidate() {
        ioQueue.async {
            self.isInvalidated = true
            self.closeActiveUnlocked()
        }
    }

    func resetOpenFileHandle() {
        ioQueue.async {
            self.closeOpenFileUnlocked()
        }
    }

    func readChunk(afcPath: String, offset: Int64, length: Int64) async throws -> Data {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            ioQueue.async {
                guard !self.isInvalidated else {
                    cont.resume(throwing: ResumableCopierError.sourceUnavailable("iPhone disconnected from USB."))
                    return
                }
                do {
                    let data = try self.readChunkUnlocked(afcPath: afcPath, offset: offset, length: length)
                    cont.resume(returning: data)
                } catch {
                    self.closeActiveUnlocked()
                    cont.resume(throwing: error)
                }
            }
        }
    }

    private func ensureChannelUnlocked() throws -> MobileDeviceAFCBridge.AFCChannel {
        if let existing = activeChannel {
            return existing
        }
        guard bridge.connect(amDevice) == 0 else {
            throw ResumableCopierError.sourceUnavailable("Unable to connect to iPhone over USB (check cable connection).")
        }
        defer { _ = bridge.disconnect(amDevice) }

        if bridge.isPaired(amDevice) == 0 {
            _ = bridge.pair(amDevice)
        }
        guard bridge.validatePairing(amDevice) == 0, bridge.startSession(amDevice) == 0 else {
            throw ResumableCopierError.sourceUnavailable("Unlock your iPhone and tap \"Trust This Computer\" to continue copying.")
        }
        defer { _ = bridge.stopSession(amDevice) }

        var svcConn: UnsafeMutableRawPointer?
        guard bridge.secureStartService(amDevice, "com.apple.afc" as CFString, nil, &svcConn) == 0,
              let sc = svcConn else {
            throw ResumableCopierError.sourceUnavailable("Unable to open Apple File Conduit (com.apple.afc) on iPhone.")
        }

        var afcConn: UnsafeMutableRawPointer?
        let sock = bridge.getSocket(sc)
        guard sock >= 0, bridge.afcOpen(sock, 0, &afcConn) == 0, let afc = afcConn else {
            _ = bridge.invalidateService(sc)
            Unmanaged<AnyObject>.fromOpaque(sc).release()
            throw ResumableCopierError.sourceUnavailable("Failed to initialize USB AFC socket stream.")
        }

        let ch = MobileDeviceAFCBridge.AFCChannel(serviceConn: sc, afcConn: afc)
        self.activeChannel = ch
        return ch
    }

    private func readChunkUnlocked(afcPath: String, offset: Int64, length: Int64) throws -> Data {
        guard length > 0 else { return Data() }
        let ch = try ensureChannelUnlocked()

        // Reuse the open AFCFileRef when reading sequential 2 MB chunks of the same file!
        if openFilePath != afcPath {
            closeOpenFileUnlocked()
            var ref: UInt64 = 0
            guard bridge.afcFileRefOpen(ch.afcConn, afcPath, 1, &ref) == 0 else {
                throw ResumableCopierError.sourceUnavailable("Unable to open \"\(afcPath)\" on iPhone (cable disconnected or file removed).")
            }
            openFilePath = afcPath
            openFileRef = ref
            openFileCursor = 0
        }

        // Exact POSIX byte-offset seek on iPhone when resuming a partial `.explorer.part` file!
        if openFileCursor != offset {
            guard bridge.afcFileRefSeek(ch.afcConn, openFileRef, offset, SEEK_SET) == 0 else {
                throw ResumableCopierError.sourceUnavailable("Failed to seek to byte \(offset) in \"\(afcPath)\" on iPhone.")
            }
            openFileCursor = offset
        }

        let targetCount = Int(length)
        var buffer = Data(count: targetCount)
        var totalRead = 0

        try buffer.withUnsafeMutableBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            while totalRead < targetCount {
                var burst = min(262_144, targetCount - totalRead) // 256 KB USB bursts
                let rc = bridge.afcFileRefRead(ch.afcConn, openFileRef, base.advanced(by: totalRead), &burst)
                if rc != 0 {
                    throw ResumableCopierError.sourceUnavailable("USB read interrupted while copying \"\((afcPath as NSString).lastPathComponent)\" (AFC code \(rc)).")
                }
                if burst == 0 {
                    break
                }
                totalRead += burst
                openFileCursor += Int64(burst)
            }
        }

        if totalRead < targetCount {
            buffer.count = totalRead
        }
        // Auto-close file handle when reaching short/final read
        if totalRead < targetCount {
            closeOpenFileUnlocked()
        }
        return buffer
    }

    private func closeOpenFileUnlocked() {
        if openFilePath != nil, let ch = activeChannel {
            _ = bridge.afcFileRefClose(ch.afcConn, openFileRef)
        }
        openFilePath = nil
        openFileRef = 0
        openFileCursor = 0
    }

    private func closeActiveUnlocked() {
        closeOpenFileUnlocked()
        if let ch = activeChannel {
            ch.close(using: bridge)
            activeChannel = nil
        }
    }
}

// MARK: - 3. Connected iPhone / iPad / Camera Model (Direct USB AFC Primary + PTP Fallback)

final class ConnectedIOSDevice: NSObject, ObservableObject, Identifiable, ICCameraDeviceDelegate {
    enum Backend {
        case usbAFC(amDevice: UnsafeMutableRawPointer, streamReader: AFCStreamingReader)
        case ptpCamera(camera: ICCameraDevice)
    }

    let backend: Backend
    let id: String

    @Published var name: String
    @Published var isLocked: Bool
    @Published var isScanningCatalog: Bool = false
    @Published var isCatalogReady: Bool = false
    @Published var batteryLevel: Int?
    @Published var items: [PortableTransferItem] = []
    @Published var totalDeviceBytes: Int64 = 0
    @Published var deviceFolders: [String] = []
    @Published var thumbnails: [String: NSImage] = [:]
    @Published var statusMessage: String = "Connecting to device..."

    var onCatalogUpdated: ((ConnectedIOSDevice) -> Void)?
    var onCatalogBecameReady: ((ConnectedIOSDevice) -> Void)?
    private var scanGeneration: Int = 0

    var isDirectUSBAFC: Bool {
        if case .usbAFC = backend { return true }
        return false
    }

    var ptpCamera: ICCameraDevice? {
        if case let .ptpCamera(cam) = backend { return cam }
        return nil
    }

    // Init 1: Direct High-Speed USB Apple File Conduit (`MobileDevice.framework` -> `com.apple.afc`)
    init(amDevice: UnsafeMutableRawPointer, udid: String, initialName: String, battery: Int?, locked: Bool) {
        MobileDeviceAFCBridge.shared.retainDevice(amDevice)
        let reader = AFCStreamingReader(amDevice: amDevice)
        self.backend = .usbAFC(amDevice: amDevice, streamReader: reader)
        self.id = udid
        self.name = initialName
        self.batteryLevel = battery
        self.isLocked = locked
        super.init()
        openSessionAndCatalog()
    }

    // Init 2: Standard ImageCaptureCore PTP Camera Fallback (for non-iOS digital cameras)
    init(camera: ICCameraDevice) {
        self.backend = .ptpCamera(camera: camera)
        let rawID = camera.uuidString ?? camera.serialNumberString ?? camera.persistentIDString ?? camera.name ?? UUID().uuidString
        self.id = rawID
        self.name = camera.name ?? "Camera"
        self.isLocked = camera.isAccessRestrictedAppleDevice
        super.init()
        camera.delegate = self
        openSessionAndCatalog()
    }

    deinit {
        switch backend {
        case let .usbAFC(amDevice, streamReader):
            streamReader.invalidate()
            MobileDeviceAFCBridge.shared.releaseDevice(amDevice)
        case let .ptpCamera(camera):
            camera.delegate = nil
        }
    }

    func openSessionAndCatalog() {
        switch backend {
        case let .usbAFC(amDevice, streamReader):
            scanViaDirectUSBAFC(amDevice: amDevice, streamReader: streamReader)
        case let .ptpCamera(camera):
            refreshPTPMetadata(camera)
            if !camera.hasOpenSession {
                camera.requestOpenSession()
            } else {
                rebuildPTPMediaCatalog(camera)
            }
        }
    }

    // MARK: High-Speed 4-Channel Parallel USB AFC Catalog Scanner (14,000+ files in ~2.5s!)

    private func scanViaDirectUSBAFC(amDevice: UnsafeMutableRawPointer, streamReader: AFCStreamingReader) {
        let bridge = MobileDeviceAFCBridge.shared
        guard bridge.isAvailable else { return }

        scanGeneration += 1
        let gen = scanGeneration
        isScanningCatalog = true
        statusMessage = "Connecting to \(name) via high-speed USB..."

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }

            guard bridge.connect(amDevice) == 0 else {
                await MainActor.run {
                    guard self.scanGeneration == gen else { return }
                    self.isScanningCatalog = false
                    self.statusMessage = "Unable to reach \(self.name) over USB. Check cable and click Reload."
                }
                return
            }

            if bridge.isPaired(amDevice) == 0 {
                _ = bridge.pair(amDevice)
            }
            let pairedOK = (bridge.validatePairing(amDevice) == 0 && bridge.startSession(amDevice) == 0)
            guard pairedOK else {
                _ = bridge.disconnect(amDevice)
                await MainActor.run {
                    guard self.scanGeneration == gen else { return }
                    self.isLocked = true
                    self.isScanningCatalog = false
                    self.statusMessage = "Unlock \"\(self.name)\" and tap \"Trust This Computer\" on your iPhone screen, then click Reload ↻."
                }
                return
            }

            let freshName = (bridge.copyValue(amDevice, nil, "DeviceName" as CFString)?.takeRetainedValue() as? String) ?? self.name
            let freshBattery = (bridge.copyValue(amDevice, "com.apple.mobile.battery" as CFString, "BatteryCurrentCapacity" as CFString)?.takeRetainedValue() as? NSNumber)?.intValue

            // Open up to 4 parallel USB AFC channels for fast metadata indexing
            var channels: [MobileDeviceAFCBridge.AFCChannel] = []
            for _ in 0..<4 {
                var sc: UnsafeMutableRawPointer?
                if bridge.secureStartService(amDevice, "com.apple.afc" as CFString, nil, &sc) == 0, let sc {
                    let sock = bridge.getSocket(sc)
                    var afc: UnsafeMutableRawPointer?
                    if sock >= 0, bridge.afcOpen(sock, 0, &afc) == 0, let afc {
                        channels.append(MobileDeviceAFCBridge.AFCChannel(serviceConn: sc, afcConn: afc))
                    } else {
                        _ = bridge.invalidateService(sc)
                        Unmanaged<AnyObject>.fromOpaque(sc).release()
                    }
                }
            }
            _ = bridge.stopSession(amDevice)
            _ = bridge.disconnect(amDevice)

            guard !channels.isEmpty else {
                await MainActor.run {
                    guard self.scanGeneration == gen else { return }
                    self.isLocked = true
                    self.isScanningCatalog = false
                    self.statusMessage = "Unlock \"\(freshName)\" and tap \"Trust\" to browse iPhone files, then click Reload ↻."
                }
                return
            }

            defer {
                for ch in channels { ch.close(using: bridge) }
            }

            await MainActor.run {
                guard self.scanGeneration == gen else { return }
                self.name = freshName
                if let b = freshBattery, b > 0 { self.batteryLevel = b }
                self.isLocked = false
                self.statusMessage = "Scanning \(freshName) via USB..."
            }

            // Build list of user media/file directories on iPhone:
            // 1) `/DCIM/<112APPLE..100APPLE>` sorted newest first so recent photos/videos appear first!
            // 2) `/Downloads`, `/Recordings` (Voice Memos), `/Books`, `/Podcasts`, `/Purchases`
            let primaryAFC = channels[0].afcConn
            var scanTargets: [(afcDir: String, label: String, relSubdir: String)] = []

            let dcimSubfolders = bridge.listDirectory(afc: primaryAFC, path: "/DCIM").sorted(by: >)
            for sub in dcimSubfolders where !sub.hasPrefix(".") {
                scanTargets.append(("/DCIM/\(sub)", "DCIM/\(sub)", "DCIM/\(sub)"))
            }

            let extraRoots = ["Downloads", "Recordings", "Books", "Podcasts", "Purchases"]
            let rootEntries = Set(bridge.listDirectory(afc: primaryAFC, path: "/"))
            for rootFolder in extraRoots where rootEntries.contains(rootFolder) {
                scanTargets.append(("/\(rootFolder)", rootFolder, rootFolder))
                // Include 1 level of subfolders inside Downloads / Books / Recordings if present
                for child in bridge.listDirectory(afc: primaryAFC, path: "/\(rootFolder)") where !child.hasPrefix(".") {
                    if let st = bridge.statPath(afc: primaryAFC, path: "/\(rootFolder)/\(child)"), st.isDirectory {
                        scanTargets.append(("/\(rootFolder)/\(child)", "\(rootFolder)/\(child)", "\(rootFolder)/\(child)"))
                    }
                }
            }

            // Parallel folder worker queue across `channels`
            final class ScanCollector {
                private let lock = NSLock()
                private var nextTargetIndex = 0
                private var collected: [PortableTransferItem] = []
                private var folderSet = Set<String>()
                private var totalBytes: Int64 = 0
                private var lastReportedCount = 0

                func nextTarget(from list: [(afcDir: String, label: String, relSubdir: String)]) -> (afcDir: String, label: String, relSubdir: String)? {
                    lock.lock()
                    defer { lock.unlock() }
                    guard nextTargetIndex < list.count else { return nil }
                    let t = list[nextTargetIndex]
                    nextTargetIndex += 1
                    return t
                }

                func appendBatch(_ batch: [PortableTransferItem], folderLabel: String) -> Int? {
                    guard !batch.isEmpty else { return nil }
                    lock.lock()
                    defer { lock.unlock() }
                    collected.append(contentsOf: batch)
                    folderSet.insert(folderLabel)
                    for it in batch { totalBytes += it.byteSize }
                    if collected.count - lastReportedCount >= 600 {
                        lastReportedCount = collected.count
                        return collected.count
                    }
                    return nil
                }

                func finalizeResult() -> (items: [PortableTransferItem], folders: [String], bytes: Int64) {
                    lock.lock()
                    defer { lock.unlock() }
                    let sorted = collected.sorted {
                        if $0.createdDate != $1.createdDate { return $0.createdDate > $1.createdDate }
                        return $0.name > $1.name
                    }
                    let folders = folderSet.sorted { a, b in
                        let aDCIM = a.hasPrefix("DCIM/")
                        let bDCIM = b.hasPrefix("DCIM/")
                        if aDCIM && bDCIM { return a > b } // Newest DCIM folder first
                        if aDCIM != bDCIM { return aDCIM }
                        return a < b
                    }
                    return (sorted, folders, totalBytes)
                }
            }

            let collector = ScanCollector()
            let readerRef = streamReader
            let activeChannels = channels
            let targetsSnapshot = scanTargets

            DispatchQueue.concurrentPerform(iterations: activeChannels.count) { workerIdx in
                let afc = activeChannels[workerIdx].afcConn
                while let target = collector.nextTarget(from: targetsSnapshot) {
                    let filenames = bridge.listDirectory(afc: afc, path: target.afcDir)
                    var folderItems: [PortableTransferItem] = []
                    folderItems.reserveCapacity(filenames.count)

                    for fname in filenames where !fname.hasPrefix(".") {
                        let fullAFCPath = "\(target.afcDir)/\(fname)"
                        guard let st = bridge.statPath(afc: afc, path: fullAFCPath),
                              st.isRegularFile else { continue }

                        let resumeKey = "\(target.label)/\(fname):\(st.byteSize)"
                        folderItems.append(
                            PortableTransferItem(
                                id: resumeKey,
                                name: fname,
                                relativeSubdirectory: target.relSubdir,
                                deviceFolderLabel: target.label,
                                byteSize: st.byteSize,
                                createdDate: st.createdDate,
                                modifiedDate: st.modifiedDate,
                                category: PortableTransferItem.classifyCategory(filename: fname),
                                readChunkHandler: { offset, length in
                                    try await readerRef.readChunk(afcPath: fullAFCPath, offset: offset, length: length)
                                },
                                fallbackDownloadHandler: nil,
                                requestThumbnailHandler: nil
                            )
                        )
                    }

                    if let milestoneCount = collector.appendBatch(folderItems, folderLabel: target.label) {
                        Task { @MainActor [weak self] in
                            guard let self, self.scanGeneration == gen else { return }
                            self.statusMessage = "Indexing \(freshName) via USB... \(milestoneCount.formatted()) files found"
                        }
                    }
                }
            }

            let finalRes = collector.finalizeResult()
            await MainActor.run {
                guard self.scanGeneration == gen else { return }
                self.items = finalRes.items
                self.deviceFolders = finalRes.folders
                self.totalDeviceBytes = finalRes.bytes
                self.isScanningCatalog = false
                self.isCatalogReady = true
                let sizeLabel = finalRes.bytes.formatted(.byteCount(style: .file))
                self.statusMessage = "\(finalRes.items.count.formatted()) items (\(sizeLabel)) ready on \(freshName)"
                self.onCatalogUpdated?(self)
                self.onCatalogBecameReady?(self)
            }
        }
    }

    // MARK: Fallback PTP Camera Implementation (`ImageCaptureCore` for non-iOS Digital Cameras)

    private func refreshPTPMetadata(_ camera: ICCameraDevice) {
        name = camera.name ?? "Camera"
        isLocked = camera.isAccessRestrictedAppleDevice
        if camera.batteryLevelAvailable && camera.batteryLevel > 0 {
            batteryLevel = camera.batteryLevel
        }
        if isLocked {
            statusMessage = "Unlock \(name) and tap \"Trust\" to browse files."
        }
    }

    private func rebuildPTPMediaCatalog(_ camera: ICCameraDevice) {
        refreshPTPMetadata(camera)
        let rawFiles = (camera.mediaFiles ?? []).compactMap { $0 as? ICCameraFile }
        var totalBytes: Int64 = 0
        var folders = Set<String>()

        let mapped: [PortableTransferItem] = rawFiles.compactMap { icFile in
            guard let filename = icFile.name, !filename.isEmpty else { return nil }
            let size = Int64(icFile.fileSize)
            let folderName = icFile.parentFolder?.name ?? "DCIM"
            let key = "\(folderName)/\(filename):\(size)"
            let created = icFile.creationDate ?? icFile.modificationDate ?? Date()
            let modified = icFile.modificationDate ?? created
            totalBytes += size
            folders.insert(folderName)

            if let cgThumb = icFile.thumbnail {
                thumbnails[key] = NSImage(cgImage: cgThumb, size: NSSize(width: 64, height: 64))
            }

            return PortableTransferItem(
                id: key,
                name: filename,
                relativeSubdirectory: folderName,
                deviceFolderLabel: folderName,
                byteSize: size,
                createdDate: created,
                modifiedDate: modified,
                category: PortableTransferItem.classifyCategory(filename: filename),
                readChunkHandler: { [weak icFile] offset, length in
                    guard let icFile, icFile.device?.hasOpenSession == true else {
                        throw ResumableCopierError.sourceUnavailable("Camera disconnected during transfer.")
                    }
                    return try await Self.readICCameraChunkWithTimeout(file: icFile, offset: offset, length: length)
                },
                fallbackDownloadHandler: nil,
                requestThumbnailHandler: { [weak icFile] in
                    icFile?.requestThumbnail()
                }
            )
        }
        .sorted { $0.createdDate > $1.createdDate }

        items = mapped
        totalDeviceBytes = totalBytes
        deviceFolders = folders.sorted(by: >)
        if !isLocked {
            statusMessage = "\(mapped.count.formatted()) items (\(totalBytes.formatted(.byteCount(style: .file)))) ready on \(name)"
        }
        onCatalogUpdated?(self)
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
                try await Task.sleep(nanoseconds: 18_000_000_000)
                throw ResumableCopierError.readTimeout(filename)
            }
            let first = try await group.next()!
            group.cancelAll()
            return first
        }
    }

    func didRemove(_ device: ICDevice) {}

    func device(_ device: ICDevice, didOpenSessionWithError error: Error?) {
        guard let cam = ptpCamera else { return }
        DispatchQueue.main.async {
            if let error {
                self.isLocked = cam.isAccessRestrictedAppleDevice
                self.statusMessage = error.localizedDescription
            } else {
                self.rebuildPTPMediaCatalog(cam)
            }
        }
    }

    func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {}

    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {
        DispatchQueue.main.async {
            self.isCatalogReady = true
            self.isLocked = device.isAccessRestrictedAppleDevice
            self.rebuildPTPMediaCatalog(device)
            self.onCatalogBecameReady?(self)
        }
    }

    func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {
        DispatchQueue.main.async { self.rebuildPTPMediaCatalog(camera) }
    }

    func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {
        DispatchQueue.main.async { self.rebuildPTPMediaCatalog(camera) }
    }

    func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {
        DispatchQueue.main.async { self.rebuildPTPMediaCatalog(camera) }
    }

    func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}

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
        guard let cam = ptpCamera else { return }
        DispatchQueue.main.async {
            self.isLocked = false
            if cam.hasOpenSession {
                cam.requestCloseSession()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    cam.requestOpenSession()
                }
            } else {
                cam.requestOpenSession()
            }
        }
    }
}

// MARK: - 4. Global USB iPhone / iPad Browser + Resumable Storage Copier Coordinator

struct SavedResumeManifest: Codable, Identifiable, Equatable {
    enum SourceKind: String, Codable {
        case iOSDevice
        case localOrExternalFolder
    }

    var id: String
    var sourceKind: SourceKind
    var sourceIdentifier: String
    var sourceDisplayName: String
    var destinationPath: String
    var organization: CopierFolderOrganization
    var totalFiles: Int
    var completedFileIDs: Set<String>
    var totalBytes: Int64
    var updatedAt: Date
}

private let amDeviceHotplugCallback: MobileDeviceAFCBridge.NotifyCallback = { infoRaw, cookie in
    guard let infoRaw, let cookie else { return }
    let devPtr = infoRaw.load(as: UnsafeMutableRawPointer?.self)
    let msg = infoRaw.load(fromByteOffset: 8, as: UInt32.self)
    guard let devPtr else { return }

    let bridge = MobileDeviceAFCBridge.shared
    if msg == 1 {
        bridge.retainDevice(devPtr)
        DispatchQueue.main.async {
            let mgr = Unmanaged<ResumableDeviceCopierManager>.fromOpaque(cookie).takeUnretainedValue()
            mgr.handleAMDeviceAttached(devPtr)
            bridge.releaseDevice(devPtr)
        }
    } else if msg == 2 {
        let udid = (bridge.copyDeviceID(devPtr)?.takeRetainedValue() as String?) ?? ""
        let rawAddr = Int(bitPattern: devPtr)
        DispatchQueue.main.async {
            let mgr = Unmanaged<ResumableDeviceCopierManager>.fromOpaque(cookie).takeUnretainedValue()
            mgr.handleAMDeviceDetached(udid: udid, pointerAddress: rawAddr)
        }
    }
}

final class ResumableDeviceCopierManager: NSObject, ObservableObject, ICDeviceBrowserDelegate {
    enum RunState: Equatable {
        case idle
        case scanning
        case copying
        case paused
        case interrupted(String)
        case completed(copied: Int, skippedExisting: Int, resumedPartial: Int)
    }

    static let allFoldersToken = "All Folders"

    private var deviceBrowser: ICDeviceBrowser?
    private var amSubscription: UnsafeMutableRawPointer?
    private var amPointerToDeviceID: [Int: String] = [:]
    private var cancellables = Set<AnyCancellable>()

    @Published var connectedDevices: [ConnectedIOSDevice] = []
    @Published var selectedSourceModeIsFolder: Bool = false {
        didSet { rebuildFilteredCatalog() }
    }
    @Published var selectedDeviceID: String? {
        didSet {
            deviceFolderFilter = Self.allFoldersToken
            rebuildFilteredCatalog()
        }
    }
    @Published var customSourceFolder: URL?
    @Published var folderCatalogItems: [PortableTransferItem] = []

    @Published var destinationFolder: URL
    @Published var mediaFilter: CopierMediaFilter = .all {
        didSet { rebuildFilteredCatalog() }
    }
    @Published var deviceFolderFilter: String = ResumableDeviceCopierManager.allFoldersToken {
        didSet { rebuildFilteredCatalog() }
    }
    @Published var organization: CopierFolderOrganization = .flatOrRelative {
        didSet { rebuildFilteredCatalog() }
    }
    @Published var autoResumeOnReconnect: Bool = true
    @Published var verifyExactSizeAndFlush: Bool = true
    @Published var selectedItemIDs: Set<String> = []
    @Published var searchQuery: String = "" {
        didSet { rebuildFilteredCatalog() }
    }

    // Cached O(1) Catalog & Destination Index (Zero main-thread disk syscalls on 14,000+ iPhone files!)
    @Published private(set) var filteredSourceItems: [PortableTransferItem] = []
    @Published private(set) var filteredTotalBytes: Int64 = 0
    @Published private(set) var availableDeviceFolders: [String] = [ResumableDeviceCopierManager.allFoldersToken]
    private var destinationSizesByPath: [String: Int64] = [:]
    private var destinationIndexReady: Bool = false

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

    /// Custom items provider hook (used by automated tests to simulate USB cable drops & reconnects deterministically!)
    var simulatedSourceProvider: (() -> (id: String, name: String, items: [PortableTransferItem])?)? {
        didSet {
            rebuildDestinationDiskIndexSynchronously()
            rebuildFilteredCatalog()
        }
    }

    override init() {
        let defaultDest = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures")
            .appendingPathComponent("iPhone Transfers")
        self.destinationFolder = defaultDest
        super.init()

        loadExistingManifestIfPresent(in: defaultDest)
        refreshDestinationDiskIndexAsync()

        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didMountNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshDestinationDiskIndexAsync()
                self?.attemptAutoResumeIfWaiting()
            }
            .store(in: &cancellables)
    }

    deinit {
        activeTask?.cancel()
        if let sub = amSubscription, MobileDeviceAFCBridge.shared.isAvailable {
            _ = MobileDeviceAFCBridge.shared.unsubscribe(sub)
            amSubscription = nil
        }
        if let browser = deviceBrowser {
            browser.delegate = nil
            if browser.isBrowsing {
                browser.stop()
            }
        }
    }

    func startDeviceBrowser() {
        // 1. Primary Direct High-Speed USB AFC (`MobileDevice.framework` over `usbmuxd`)
        let bridge = MobileDeviceAFCBridge.shared
        if bridge.isAvailable && amSubscription == nil {
            let cookie = Unmanaged.passUnretained(self).toOpaque()
            var sub: UnsafeMutableRawPointer?
            if bridge.subscribe(amDeviceHotplugCallback, 0, 0, cookie, &sub) == 0 {
                self.amSubscription = sub
            }
        }

        // 2. Fallback PTP Camera Browser (`ImageCaptureCore` for non-iOS DSLR/mirrorless cameras)
        if deviceBrowser == nil {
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
    }

    // MARK: Direct USB AFC Hotplug Handlers

    fileprivate func handleAMDeviceAttached(_ devPtr: UnsafeMutableRawPointer) {
        let bridge = MobileDeviceAFCBridge.shared
        let udid = (bridge.copyDeviceID(devPtr)?.takeRetainedValue() as String?) ?? UUID().uuidString
        if connectedDevices.contains(where: { $0.id == udid }) { return }

        var devName = "iPhone"
        var battery: Int?
        var locked = false

        if bridge.connect(devPtr) == 0 {
            if let nm = bridge.copyValue(devPtr, nil, "DeviceName" as CFString)?.takeRetainedValue() as? String, !nm.isEmpty {
                devName = nm
            }
            if bridge.isPaired(devPtr) != 0 && bridge.validatePairing(devPtr) == 0 && bridge.startSession(devPtr) == 0 {
                if let nm = bridge.copyValue(devPtr, nil, "DeviceName" as CFString)?.takeRetainedValue() as? String, !nm.isEmpty {
                    devName = nm
                }
                if let bat = (bridge.copyValue(devPtr, "com.apple.mobile.battery" as CFString, "BatteryCurrentCapacity" as CFString)?.takeRetainedValue() as? NSNumber)?.intValue, bat > 0 {
                    battery = bat
                }
                _ = bridge.stopSession(devPtr)
            } else {
                locked = true
            }
            _ = bridge.disconnect(devPtr)
        }

        // Remove any duplicate slow PTP entry with the same iPhone name so the user only sees the fast USB AFC entry!
        connectedDevices.removeAll { !$0.isDirectUSBAFC && $0.name == devName }

        let wrapper = ConnectedIOSDevice(
            amDevice: devPtr,
            udid: udid,
            initialName: devName,
            battery: battery,
            locked: locked
        )
        amPointerToDeviceID[Int(bitPattern: devPtr)] = udid
        registerDeviceWrapper(wrapper, preferSelection: true)
    }

    fileprivate func handleAMDeviceDetached(udid: String, pointerAddress: Int) {
        let resolvedID = !udid.isEmpty ? udid : (amPointerToDeviceID[pointerAddress] ?? "")
        amPointerToDeviceID.removeValue(forKey: pointerAddress)
        guard !resolvedID.isEmpty else { return }

        connectedDevices.removeAll { $0.id == resolvedID }
        if selectedDeviceID == resolvedID {
            selectedDeviceID = connectedDevices.first?.id
        }
        rebuildFilteredCatalog()
    }

    private func registerDeviceWrapper(_ wrapper: ConnectedIOSDevice, preferSelection: Bool) {
        wrapper.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        wrapper.onCatalogUpdated = { [weak self] _ in
            self?.rebuildFilteredCatalog()
        }
        wrapper.onCatalogBecameReady = { [weak self] dev in
            guard let self else { return }
            if self.selectedDeviceID == nil {
                self.selectedDeviceID = dev.id
            }
            self.rebuildFilteredCatalog()
            self.attemptAutoResumeIfWaiting()
        }
        connectedDevices.append(wrapper)
        if preferSelection || selectedDeviceID == nil {
            selectedDeviceID = wrapper.id
            selectedSourceModeIsFolder = false
        }
        rebuildFilteredCatalog()
    }

    // MARK: ICDeviceBrowserDelegate (Non-iOS Digital Cameras Fallback)

    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        guard let camera = device as? ICCameraDevice else { return }
        DispatchQueue.main.async {
            let camName = camera.name ?? ""
            // Skip duplicate PTP entry if Direct USB AFC already attached this iPhone/iPad!
            if self.connectedDevices.contains(where: { $0.isDirectUSBAFC && ($0.name == camName || !$0.id.isEmpty && camName == $0.name) }) {
                return
            }
            if self.connectedDevices.contains(where: { $0.ptpCamera == camera }) { return }
            let wrapper = ConnectedIOSDevice(camera: camera)
            self.registerDeviceWrapper(wrapper, preferSelection: false)
        }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        DispatchQueue.main.async {
            self.connectedDevices.removeAll { $0.ptpCamera == device }
            if let sel = self.selectedDeviceID, !self.connectedDevices.contains(where: { $0.id == sel }) {
                self.selectedDeviceID = self.connectedDevices.first?.id
            }
            self.rebuildFilteredCatalog()
        }
    }

    // MARK: Source Items & O(1) "Already Copied / Partial .part" Destination Index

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

    private func scanDestinationSizes(in root: URL) -> [String: Int64] {
        var map: [String: Int64] = [:]
        guard FileManager.default.fileExists(atPath: root.path) else { return map }
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        if let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants]
        ) {
            for case let fileURL as URL in enumerator {
                if let vals = try? fileURL.resourceValues(forKeys: Set(keys)),
                   vals.isRegularFile == true {
                    map[fileURL.standardizedFileURL.path] = Int64(vals.fileSize ?? 0)
                }
            }
        }
        return map
    }

    func rebuildDestinationDiskIndexSynchronously() {
        destinationSizesByPath = scanDestinationSizes(in: destinationFolder)
        destinationIndexReady = true
    }

    func refreshDestinationDiskIndexAsync() {
        let root = destinationFolder
        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            let scanned = self.scanDestinationSizes(in: root)
            await MainActor.run {
                guard self.destinationFolder.standardizedFileURL.path == root.standardizedFileURL.path else { return }
                self.destinationSizesByPath = scanned
                self.destinationIndexReady = true
                self.rebuildFilteredCatalog()
            }
        }
    }

    func destinationState(for item: PortableTransferItem) -> ItemDestinationState {
        let targetDir = organization.destinationDirectory(base: destinationFolder, item: item)
        let finalPath = targetDir.appendingPathComponent(item.name).standardizedFileURL.path
        let partPath = targetDir.appendingPathComponent(item.name + partSuffix).standardizedFileURL.path

        if destinationIndexReady && simulatedSourceProvider == nil {
            if let diskSize = destinationSizesByPath[finalPath], diskSize == item.byteSize {
                return .completedOnDisk
            }
            if let partSize = destinationSizesByPath[partPath], partSize > 0 {
                return .partialBytes(min(partSize, item.byteSize))
            }
            return .notCopied
        }

        // Fallback direct stat (used in fast unit tests or before async index finishes)
        if let attrs = try? FileManager.default.attributesOfItem(atPath: finalPath),
           let diskSize = (attrs[.size] as? NSNumber)?.int64Value,
           diskSize == item.byteSize {
            return .completedOnDisk
        }
        if let partAttrs = try? FileManager.default.attributesOfItem(atPath: partPath),
           let partSize = (partAttrs[.size] as? NSNumber)?.int64Value,
           partSize > 0 {
            return .partialBytes(min(partSize, item.byteSize))
        }
        return .notCopied
    }

    func rebuildFilteredCatalog() {
        let all = allSourceItems

        // Update available folder filter options
        if selectedSourceModeIsFolder {
            let folderLabels = Set(all.map(\.deviceFolderLabel)).sorted()
            availableDeviceFolders = [Self.allFoldersToken] + folderLabels
        } else if let dev = activeDevice, !dev.deviceFolders.isEmpty {
            availableDeviceFolders = [Self.allFoldersToken] + dev.deviceFolders
        } else {
            let folderLabels = Set(all.map(\.deviceFolderLabel)).sorted(by: >)
            availableDeviceFolders = [Self.allFoldersToken] + folderLabels
        }

        let activeFolder = availableDeviceFolders.contains(deviceFolderFilter) ? deviceFolderFilter : Self.allFoldersToken
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        var totalBytes: Int64 = 0
        var out: [PortableTransferItem] = []
        out.reserveCapacity(min(all.count, 4096))

        for item in all {
            if activeFolder != Self.allFoldersToken && item.deviceFolderLabel != activeFolder {
                continue
            }
            if !q.isEmpty && !item.name.localizedCaseInsensitiveContains(q) && !item.deviceFolderLabel.localizedCaseInsensitiveContains(q) {
                continue
            }
            let keep: Bool
            switch mediaFilter {
            case .all:
                keep = true
            case .uncopiedOnly:
                keep = destinationState(for: item) != .completedOnDisk
            case .videosOnly:
                keep = item.category == .video
            case .photosOnly:
                keep = item.category == .photo || item.category == .sidecarOrRaw
            case .audioAndDocsOnly:
                keep = item.category == .audio || item.category == .document
            }
            if keep {
                out.append(item)
                totalBytes += item.byteSize
            }
        }

        filteredSourceItems = out
        filteredTotalBytes = totalBytes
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
                self.rebuildFilteredCatalog()
                self.attemptAutoResumeIfWaiting()
            }
        }
    }

    func setDestinationFolder(_ url: URL) {
        destinationFolder = url
        loadExistingManifestIfPresent(in: url)
        rebuildDestinationDiskIndexSynchronously()
        rebuildFilteredCatalog()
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

        rebuildFilteredCatalog()
        let pool = onlySelected && !selectedItemIDs.isEmpty
            ? allSourceItems.filter { selectedItemIDs.contains($0.id) }
            : filteredSourceItems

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
        refreshDestinationDiskIndexAsync()
    }

    func attemptAutoResumeIfWaiting() {
        guard autoResumeOnReconnect else { return }
        guard case .interrupted = runState else { return }

        let destParent = destinationFolder.deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: destinationFolder.path) ||
              FileManager.default.fileExists(atPath: destParent.path) else {
            return
        }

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
            let finalStdPath = finalURL.standardizedFileURL.path
            let partStdPath = partURL.standardizedFileURL.path

            // 1. Check if file was ALREADY completely copied in an earlier run -> Instant 0ms Skip!
            if let attrs = try? FileManager.default.attributesOfItem(atPath: finalURL.path),
               let existingSize = (attrs[.size] as? NSNumber)?.int64Value,
               existingSize == item.byteSize {
                skippedCount += 1
                completedIDs.insert(item.id)
                let skippedSnap = skippedCount
                await MainActor.run {
                    self.destinationSizesByPath[finalStdPath] = item.byteSize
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
                    self.destinationSizesByPath[partStdPath] = startOffsetSnap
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

                            if bytesSinceSync >= 8 * 1024 * 1024 {
                                try writer.synchronize()
                                bytesSinceSync = 0
                            }

                            windowBytes += written
                            let now = ProcessInfo.processInfo.systemUptime
                            let elapsed = now - lastSampleTime
                            let fileProg = Double(offset) / Double(max(1, item.byteSize))
                            let curOffsetSnap = offset

                            if elapsed >= 0.14 {
                                let mbps = (Double(windowBytes) / (1024.0 * 1024.0)) / elapsed
                                windowBytes = 0
                                lastSampleTime = now
                                await MainActor.run {
                                    self.destinationSizesByPath[partStdPath] = curOffsetSnap
                                    self.currentFileProgress = fileProg
                                    self.bytesCopiedTotal = min(self.bytesTargetTotal, self.bytesCopiedTotal + written)
                                    self.recordSpeedSample(mbps)
                                }
                            } else {
                                await MainActor.run {
                                    self.destinationSizesByPath[partStdPath] = curOffsetSnap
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
                    self.destinationSizesByPath.removeValue(forKey: partStdPath)
                    self.destinationSizesByPath[finalStdPath] = item.byteSize
                    self.filesProcessed = idx + 1
                    self.currentFileProgress = 1.0
                    self.saveManifest(manifestSnap, in: destinationRoot)
                }
            } catch {
                manifest.completedFileIDs = completedIDs
                manifest.updatedAt = Date()
                let manifestSnap = manifest
                let savedPartBytes = ((try? FileManager.default.attributesOfItem(atPath: partURL.path)[.size] as? NSNumber)?.int64Value) ?? 0
                let savedLabel = savedPartBytes > 0 ? " (\(savedPartBytes.formatted(.byteCount(style: .file))) saved in .part)" : ""
                await MainActor.run {
                    if savedPartBytes > 0 {
                        self.destinationSizesByPath[partStdPath] = savedPartBytes
                    }
                    self.saveManifest(manifestSnap, in: destinationRoot)
                    self.rebuildFilteredCatalog()
                }
                await transitionToInterrupted(
                    reason: "Stopped on \"\(item.name)\"\(savedLabel): \(error.localizedDescription). Reconnect iPhone/drive or click Resume."
                )
                return
            }
        }

        // Close any cached AFC file handle at end of batch
        if case let .usbAFC(_, reader)? = activeDevice?.backend {
            reader.resetOpenFileHandle()
        }

        let finalCopied = newlyCopiedCount
        let finalSkipped = skippedCount
        let finalResumed = resumedCount
        await MainActor.run {
            self.currentSpeedMBps = 0
            self.bytesCopiedTotal = self.bytesTargetTotal
            self.removeManifest(in: destinationRoot)
            self.rebuildFilteredCatalog()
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

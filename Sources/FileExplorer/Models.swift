import AppKit
import CryptoKit
import Foundation
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

let windowsBlue = Color(red: 0.05, green: 0.48, blue: 0.88)
let windowsBlueLight = Color(red: 0.22, green: 0.63, blue: 0.96)

let fluentAccentGradient = LinearGradient(
    colors: [windowsBlue, windowsBlueLight],
    startPoint: .topLeading,
    endPoint: .bottomTrailing
)

let storageSafeGradient = LinearGradient(
    colors: [Color(red: 0.06, green: 0.50, blue: 0.90), Color(red: 0.18, green: 0.68, blue: 0.95)],
    startPoint: .leading,
    endPoint: .trailing
)

let storageWarnGradient = LinearGradient(
    colors: [Color.orange, Color.red],
    startPoint: .leading,
    endPoint: .trailing
)

// MARK: - Finder Color Tags

enum FinderTag: String, CaseIterable, Identifiable {
    case red = "Red"
    case orange = "Orange"
    case yellow = "Yellow"
    case green = "Green"
    case blue = "Blue"
    case purple = "Purple"
    case gray = "Gray"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .blue: return .blue
        case .purple: return .purple
        case .gray: return .gray
        }
    }

    var nsColor: NSColor {
        switch self {
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        case .gray: return .systemGray
        }
    }

    var dotImage: NSImage {
        let size: CGFloat = 12
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let insetRect = rect.insetBy(dx: 1, dy: 1)
            let path = NSBezierPath(ovalIn: insetRect)
            self.nsColor.setFill()
            path.fill()
            NSColor.black.withAlphaComponent(0.18).setStroke()
            path.lineWidth = 0.8
            path.stroke()
            return true
        }
        img.isTemplate = false
        return img
    }
    static func from(name: String) -> FinderTag? {
        let cleaned = name.components(separatedBy: "\n").first ?? name
        return Self.allCases.first { $0.rawValue.caseInsensitiveCompare(cleaned) == .orderedSame }
    }
}

// MARK: - View, Sort & Filter Modes

enum ViewMode: String, CaseIterable, Identifiable {
    case details = "Details"
    case largeIcons = "Large Icons"
    case mediumIcons = "Medium Icons"
    case tiles = "Tiles"
    case columns = "Columns"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .details: return "list.bullet"
        case .largeIcons: return "square.grid.2x2"
        case .mediumIcons: return "square.grid.3x3"
        case .tiles: return "rectangle.grid.2x2"
        case .columns: return "rectangle.split.3x1"
        }
    }
}

enum GroupField: String, CaseIterable, Identifiable {
    case none = "None"
    case kind = "Type"
    case dateModified = "Date Modified"
    case size = "Size"
    case tag = "Tag"

    var id: String { rawValue }
}

enum SearchKindFilter: String, CaseIterable, Identifiable {
    case all = "All Types"
    case folders = "Folders"
    case documents = "Documents"
    case images = "Images"
    case code = "Code & Text"
    case media = "Audio & Video"
    case archives = "Archives"

    var id: String { rawValue }

    func matches(_ item: FileItem) -> Bool {
        switch self {
        case .all:
            return true
        case .folders:
            return item.isFolder
        case .documents:
            let ext = item.fileExtension.lowercased()
            return ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "rtf", "odt", "csv"].contains(ext)
        case .images:
            let ext = item.fileExtension.lowercased()
            return ["png", "jpg", "jpeg", "gif", "webp", "svg", "heic", "tiff", "bmp", "icns", "ico"].contains(ext)
        case .code:
            let ext = item.fileExtension.lowercased()
            return ["txt", "md", "json", "xml", "yaml", "yml", "py", "swift", "js", "ts", "tsx", "jsx", "html", "css", "sh", "zsh", "c", "cpp", "h", "rs", "go", "java", "kt", "sql", "toml", "ini"].contains(ext)
        case .media:
            let ext = item.fileExtension.lowercased()
            return ["mp3", "wav", "m4a", "flac", "aac", "ogg", "mp4", "mov", "mkv", "avi", "webm"].contains(ext)
        case .archives:
            return item.isArchive
        }
    }
}

// MARK: - New File Templates

enum NewFileTemplate: String, CaseIterable, Identifiable {
    case text = "Text Document (.txt)"
    case markdown = "Markdown Document (.md)"
    case json = "JSON File (.json)"
    case python = "Python Script (.py)"
    case shell = "Shell Script (.sh)"
    case html = "HTML Page (.html)"

    var id: String { rawValue }

    var defaultFilename: String {
        switch self {
        case .text: return "New Text Document.txt"
        case .markdown: return "Untitled.md"
        case .json: return "data.json"
        case .python: return "script.py"
        case .shell: return "script.sh"
        case .html: return "index.html"
        }
    }

    var initialContent: String {
        switch self {
        case .text: return ""
        case .markdown: return "# Untitled\n\n"
        case .json: return "{\n  \n}\n"
        case .python: return "#!/usr/bin/env python3\n\n\ndef main():\n    pass\n\n\nif __name__ == \"__main__\":\n    main()\n"
        case .shell: return "#!/bin/zsh\nset -euo pipefail\n\n"
        case .html: return "<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n  <meta charset=\"UTF-8\">\n  <title>Document</title>\n</head>\n<body>\n  \n</body>\n</html>\n"
        }
    }

    var icon: String {
        switch self {
        case .text: return "doc.text"
        case .markdown: return "doc.richtext"
        case .json: return "curlybraces"
        case .python: return "chevron.left.forwardslash.chevron.right"
        case .shell: return "terminal"
        case .html: return "globe"
        }
    }
}

// MARK: - Archive Format

enum ArchiveFormat: String, CaseIterable, Identifiable {
    case zip = "ZIP Archive (.zip)"
    case tarGz = "TAR.GZ Archive (.tar.gz)"
    case tar = "TAR Archive (.tar)"

    var id: String { rawValue }

    var ext: String {
        switch self {
        case .zip: return "zip"
        case .tarGz: return "tar.gz"
        case .tar: return "tar"
        }
    }
}

// MARK: - Special Virtual Locations

enum VirtualLocation {
    static let thisPCURL = URL(fileURLWithPath: "/__THIS_PC__")
    static let iPhoneCopierURL = URL(fileURLWithPath: "/__IPHONE_COPIER__")

    static func isThisPC(_ url: URL) -> Bool {
        url.path == thisPCURL.path
    }

    static func isIPhoneCopier(_ url: URL) -> Bool {
        url.path == iPhoneCopierURL.path
    }

    static func tagURL(_ tag: FinderTag) -> URL {
        URL(fileURLWithPath: "/__TAG__/\(tag.rawValue)")
    }

    static func parseTag(_ url: URL) -> FinderTag? {
        guard url.path.hasPrefix("/__TAG__/") else { return nil }
        let raw = String(url.path.dropFirst("/__TAG__/".count))
        return FinderTag.from(name: raw)
    }

    static func isVirtual(_ url: URL) -> Bool {
        isThisPC(url) || isIPhoneCopier(url) || parseTag(url) != nil
    }
}

// MARK: - FileItem & VolumeInfo

struct FileItem: Identifiable, Hashable {
    static let resourceKeys: Set<URLResourceKey> = [
        .isDirectoryKey,
        .isPackageKey,
        .isSymbolicLinkKey,
        .isAliasFileKey,
        .isHiddenKey,
        .isUserImmutableKey,
        .contentModificationDateKey,
        .creationDateKey,
        .localizedTypeDescriptionKey,
        .fileSizeKey,
        .totalFileAllocatedSizeKey,
        .tagNamesKey,
    ]

    private static let archiveExtensions: Set<String> = [
        "zip", "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz", "cpio", "cpgz",
    ]

    let url: URL
    let name: String
    let isFolder: Bool
    let isPackage: Bool
    let isSymlink: Bool
    let isLocked: Bool
    let modified: Date
    let created: Date
    let kind: String
    let size: Int64
    let tagNames: [String]
    let posixPermissions: Int

    var id: String { url.path }
    var fileExtension: String { url.pathExtension }

    var tags: [FinderTag] {
        tagNames.compactMap(FinderTag.from)
    }

    var isArchive: Bool {
        let lower = name.lowercased()
        if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tar.bz2") || lower.hasSuffix(".tar.xz") {
            return true
        }
        return Self.archiveExtensions.contains(fileExtension.lowercased())
    }

    var permissionsString: String {
        let chars: [(Int, Character)] = [
            (0o400, "r"), (0o200, "w"), (0o100, "x"),
            (0o040, "r"), (0o020, "w"), (0o010, "x"),
            (0o004, "r"), (0o002, "w"), (0o001, "x"),
        ]
        let prefix: Character = isSymlink ? "l" : (isFolder ? "d" : "-")
        let body = String(chars.map { (posixPermissions & $0.0) != 0 ? $0.1 : "-" })
        return "\(prefix)\(body)"
    }

    var octalPermissions: String {
        String(format: "%03o", posixPermissions & 0o777)
    }

    init(_ url: URL) {
        var freshURL = url
        freshURL.removeAllCachedResourceValues()
        let values = try? freshURL.resourceValues(forKeys: Self.resourceKeys)
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        self.url = url
        self.name = url.lastPathComponent
        let dir = values?.isDirectory == true
        let pkg = values?.isPackage == true
        self.isPackage = pkg
        self.isFolder = dir && !pkg
        self.isSymlink = values?.isSymbolicLink == true || values?.isAliasFile == true
        self.isLocked = values?.isUserImmutable == true
        self.modified = values?.contentModificationDate ?? .distantPast
        self.created = values?.creationDate ?? .distantPast
        self.kind = values?.localizedTypeDescription ?? (dir ? "Folder" : "Document")
        self.size = Int64(values?.fileSize ?? values?.totalFileAllocatedSize ?? 0)
        self.tagNames = values?.tagNames ?? []
        self.posixPermissions = (attrs?[.posixPermissions] as? NSNumber)?.intValue ?? (dir ? 0o755 : 0o644)
    }
}

struct VolumeInfo: Identifiable, Hashable {
    let url: URL
    let name: String
    let totalBytes: Int64
    let availableBytes: Int64
    let isRemovable: Bool
    let isInternal: Bool
    let formatDescription: String

    var id: String { url.path }
    var usedBytes: Int64 { max(0, totalBytes - availableBytes) }
    var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(totalBytes)))
    }
    var isLowSpace: Bool { usedFraction > 0.90 }

    static func mountedVolumes() -> [VolumeInfo] {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
            .volumeIsRemovableKey,
            .volumeIsEjectableKey,
            .volumeIsInternalKey,
            .volumeLocalizedFormatDescriptionKey,
        ]
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Array(keys),
            options: [.skipHiddenVolumes]
        ) ?? [URL(fileURLWithPath: "/")]

        return urls.map { url in
            let v = try? url.resourceValues(forKeys: keys)
            let total = Int64(v?.volumeTotalCapacity ?? 0)
            let availImportant = v?.volumeAvailableCapacityForImportantUsage ?? 0
            let availBasic = Int64(v?.volumeAvailableCapacity ?? 0)
            let avail = availImportant > 0 ? availImportant : availBasic
            return VolumeInfo(
                url: url,
                name: v?.volumeName ?? displayName(url),
                totalBytes: total,
                availableBytes: avail,
                isRemovable: (v?.volumeIsRemovable == true) || (v?.volumeIsEjectable == true),
                isInternal: v?.volumeIsInternal ?? (url.path == "/"),
                formatDescription: v?.volumeLocalizedFormatDescription ?? "Volume"
            )
        }
    }
}

// MARK: - Helpers & Safe File Naming

func displayName(_ url: URL) -> String {
    if VirtualLocation.isThisPC(url) { return "This PC" }
    if VirtualLocation.isIPhoneCopier(url) { return "iPhone & Storage Copier" }
    if let tag = VirtualLocation.parseTag(url) { return "\(tag.rawValue) Tag" }
    if url.path == "/" {
        return FileManager.default.displayName(atPath: "/")
    }
    let name = FileManager.default.displayName(atPath: url.path)
    return name.isEmpty ? url.lastPathComponent : name
}

func itemCount(_ n: Int) -> String {
    n == 1 ? "1 item" : "\(n) items"
}

func itemExistsIncludingBrokenSymlink(_ url: URL) -> Bool {
    if FileManager.default.fileExists(atPath: url.path) { return true }
    return (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
}

func uniqueURL(_ name: String, in folder: URL) -> URL {
    let lower = name.lowercased()
    let compoundExts = [".tar.gz", ".tar.bz2", ".tar.xz"]
    let matchedCompound = compoundExts.first { lower.hasSuffix($0) }

    let base: String
    let extWithDot: String
    if let comp = matchedCompound {
        base = String(name.dropLast(comp.count))
        extWithDot = comp
    } else {
        let ext = (name as NSString).pathExtension
        base = (name as NSString).deletingPathExtension
        extWithDot = ext.isEmpty ? "" : ".\(ext)"
    }

    var url = folder.appendingPathComponent(name)
    var n = 2
    while itemExistsIncludingBrokenSymlink(url) {
        url = folder.appendingPathComponent("\(base) (\(n))\(extWithDot)")
        n += 1
    }
    return url
}

func isValidSingleFilename(_ name: String) -> Bool {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return false }
    if name == "." || name == ".." { return false }
    if name.contains("/") || name.contains("\0") { return false }
    return true
}

func shellEscapedPath(_ path: String) -> String {
    "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

// MARK: - Compatible Open-With App Discovery

struct AppCandidate: Identifiable, Hashable {
    let url: URL
    let name: String
    let icon: NSImage
    let menuIcon: NSImage

    var id: String { url.path }
}

func makeMenuSizedIcon(_ source: NSImage, pointSize: CGFloat = 16) -> NSImage {
    let targetSize = NSSize(width: pointSize, height: pointSize)
    let img = NSImage(size: targetSize, flipped: false) { rect in
        NSGraphicsContext.current?.imageInterpolation = .high
        source.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        return true
    }
    img.isTemplate = false
    return img
}

func compatibleApps(for itemURL: URL) -> [AppCandidate] {
    let rawURLs = NSWorkspace.shared.urlsForApplications(toOpen: itemURL)
    // Prefer /Applications and /System/Applications bundles when deduplicating by bundle ID or app name
    let prioritized = rawURLs.sorted { a, b in
        let aScore = (a.path.hasPrefix("/Applications/") || a.path.hasPrefix("/System/")) ? 0 : 1
        let bScore = (b.path.hasPrefix("/Applications/") || b.path.hasPrefix("/System/")) ? 0 : 1
        if aScore != bScore { return aScore < bScore }
        return a.path.count < b.path.count
    }

    var seenKeys = Set<String>()
    var results: [AppCandidate] = []

    for url in prioritized {
        // Skip local build/dist directory copies so only installed apps appear
        if url.path.contains("/dist/") || url.path.contains("/.build/") { continue }
        let bundleID = Bundle(url: url)?.bundleIdentifier
        let cleanName = FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
        let displayTitle = cleanName.isEmpty ? url.deletingPathExtension().lastPathComponent : cleanName
        let dedupKey = (bundleID ?? displayTitle).lowercased()
        guard !seenKeys.contains(dedupKey) else { continue }
        seenKeys.insert(dedupKey)

        let rawIcon = NSWorkspace.shared.icon(forFile: url.path)
        results.append(
            AppCandidate(
                url: url,
                name: displayTitle,
                icon: rawIcon,
                menuIcon: makeMenuSizedIcon(rawIcon, pointSize: 16)
            )
        )
    }

    return results.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
}

// MARK: - Checksums (Pure Apple CryptoKit)

struct FileChecksums: Equatable {
    let md5: String
    let sha1: String
    let sha256: String
}

func computeChecksums(for url: URL) throws -> FileChecksums {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }

    var md5 = Insecure.MD5()
    var sha1 = Insecure.SHA1()
    var sha256 = SHA256()

    while autoreleasepool(invoking: {
        let chunk = (try? handle.read(upToCount: 1024 * 1024)) ?? nil
        guard let data = chunk, !data.isEmpty else { return false }
        md5.update(data: data)
        sha1.update(data: data)
        sha256.update(data: data)
        return true
    }) {}

    return FileChecksums(
        md5: md5.finalize().map { String(format: "%02x", $0) }.joined(),
        sha1: sha1.finalize().map { String(format: "%02x", $0) }.joined(),
        sha256: sha256.finalize().map { String(format: "%02x", $0) }.joined()
    )
}

// MARK: - Folder Size Calculation

func calculateDirectorySize(at url: URL) -> Int64 {
    let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
    guard let enumerator = FileManager.default.enumerator(
        at: url,
        includingPropertiesForKeys: keys,
        options: [.skipsPackageDescendants]
    ) else { return 0 }

    var total: Int64 = 0
    for case let fileURL as URL in enumerator {
        if let vals = try? fileURL.resourceValues(forKeys: Set(keys)),
           vals.isRegularFile == true {
            total += Int64(vals.fileSize ?? 0)
        }
    }
    return total
}

// MARK: - Icon & Async QuickLook Thumbnail Views

struct FileIcon: View {
    let url: URL
    var size: CGFloat = 16
    var isFolder: Bool?

    var body: some View {
        if VirtualLocation.isThisPC(url) {
            Image(systemName: "desktopcomputer")
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(windowsBlue)
        } else if VirtualLocation.isIPhoneCopier(url) {
            Image(systemName: "iphone.and.arrow.forward")
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(windowsBlue)
        } else if let tag = VirtualLocation.parseTag(url) {
            Circle()
                .fill(tag.color)
                .frame(width: size * 0.75, height: size * 0.75)
        } else {
            let folder = isFolder ?? folderFromResourceValues
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .hueRotation(.degrees(folder ? 208 : 0))
                .brightness(folder ? 0.18 : 0)
                .saturation(folder ? 1.25 : 1.02)
                .shadow(color: .black.opacity(size >= 32 ? 0.12 : 0.04), radius: size >= 32 ? 2 : 0.5, y: 1)
        }
    }

    private var folderFromResourceValues: Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isVolumeKey])
        return values?.isDirectory == true && values?.isPackage != true && values?.isVolume != true
    }
}

final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()

    func image(for key: String) -> NSImage? {
        cache.object(forKey: key as NSString)
    }

    func set(_ image: NSImage, for key: String) {
        cache.setObject(image, forKey: key as NSString)
    }
}

struct FileThumbnailView: View {
    let item: FileItem
    let size: CGFloat
    @State private var thumbnail: NSImage?

    var body: some View {
        Group {
            if let thumbnail, !item.isFolder && !item.isPackage {
                Image(nsImage: thumbnail)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
                    )
                    .shadow(color: .black.opacity(0.14), radius: 3, y: 1.5)
            } else {
                FileIcon(url: item.url, size: size, isFolder: item.isFolder)
            }
        }
        .task(id: "\(item.id)-\(Int(size))") {
            guard !item.isFolder && !item.isPackage else { return }
            let key = "\(item.id)-\(Int(size))-\(item.modified.timeIntervalSince1970)"
            if let cached = ThumbnailCache.shared.image(for: key) {
                thumbnail = cached
                return
            }
            let scale = NSScreen.main?.backingScaleFactor ?? 2.0
            let req = QLThumbnailGenerator.Request(
                fileAt: item.url,
                size: CGSize(width: size, height: size),
                scale: scale,
                representationTypes: .thumbnail
            )
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) {
                ThumbnailCache.shared.set(rep.nsImage, for: key)
                thumbnail = rep.nsImage
            }
        }
    }
}

extension NSItemProvider {
    func loadFileURL() async -> URL? {
        await withCheckedContinuation { continuation in
            loadObject(ofClass: NSURL.self) { object, _ in
                continuation.resume(returning: (object as? NSURL).map { $0 as URL })
            }
        }
    }
}


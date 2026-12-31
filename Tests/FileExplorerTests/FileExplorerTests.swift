import Foundation
import XCTest
@testable import FileExplorer

final class FileExplorerTests: XCTestCase {
    @MainActor func testNewFoldersAreNumberedListedFirstAndRenameIsValidated() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data().write(to: dir.appending(path: "a.txt"))

        let model = Explorer(at: dir)
        model.newFolder()
        model.newFolder()
        XCTAssertEqual(model.visible.map(\.name), ["New folder", "New folder (2)", "a.txt"])
        model.search = "folder (2)"
        XCTAssertEqual(model.visible.map(\.name), ["New folder (2)"])
        model.search = ""
        XCTAssertEqual(uniqueURL("a.txt", in: dir).lastPathComponent, "a (2).txt")

        model.rename(dir.appending(path: "a.txt").path, to: "../escape.txt")
        XCTAssertNotNil(model.errorMessage)
        model.rename(dir.appending(path: "a.txt").path, to: "b.txt")
        XCTAssertEqual(model.visible.map(\.name).last, "b.txt")

        model.zip([dir.appending(path: "b.txt").path])
        XCTAssertEqual(model.visible.map(\.name).last, "b.txt.zip")
    }

    @MainActor func testDroppedFilesAreCopiedAndFoldersCannotBeDroppedIntoThemselves() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let destination = root.appending(path: "Destination")
        let source = root.appending(path: "source.txt")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try Data("dragged".utf8).write(to: source)
        defer { try? FileManager.default.removeItem(at: root) }

        let model = Explorer(at: destination)
        let provider = try XCTUnwrap(NSItemProvider(contentsOf: source))
        let loaded = await provider.loadFileURL()
        XCTAssertEqual(loaded, source)
        XCTAssertTrue(model.drop([source], into: destination))
        XCTAssertEqual(model.visible.map(\.name), ["source.txt"])
        XCTAssertEqual(try String(contentsOf: destination.appending(path: "source.txt"), encoding: .utf8), "dragged")

        XCTAssertTrue(model.drop([source], into: destination))
        XCTAssertEqual(model.visible.map(\.name), ["source (2).txt", "source.txt"])
        XCTAssertFalse(model.drop([destination], into: destination))
    }
}

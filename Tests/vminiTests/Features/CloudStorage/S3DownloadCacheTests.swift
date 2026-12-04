import XCTest
@testable import vmini

final class S3DownloadCacheTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("S3DownloadCacheTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeFile(_ connection: UUID, _ key: String) throws -> URL {
        let url = try S3DownloadCache.localURL(connectionID: connection, bucket: "data", key: key, root: root)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url)
        return url
    }

    func testRejectsKeysEscapingTheCacheFolder() throws {
        let id = UUID()
        let url = try S3DownloadCache.localURL(connectionID: id, bucket: "data", key: "a/b.parquet", root: root)
        XCTAssertTrue(url.path.hasSuffix("\(id.uuidString)/data/a/b.parquet"))
        XCTAssertThrowsError(try S3DownloadCache.localURL(connectionID: id, bucket: "data", key: "../../../escape.parquet", root: root))
    }

    func testRemoveFileDeletesItAndItsEmptyFoldersButIgnoresFilesOutsideTheCache() throws {
        let id = UUID()
        let closed = try makeFile(id, "a/b/closed.parquet")
        let sibling = try makeFile(id, "a/open.parquet")
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString).txt")
        try Data().write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }

        S3DownloadCache.removeFile(at: closed, root: root)
        S3DownloadCache.removeFile(at: outside, root: root)

        XCTAssertFalse(FileManager.default.fileExists(atPath: closed.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: closed.deletingLastPathComponent().path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sibling.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
    }

    func testPruneKeepsOnlyOpenFiles() throws {
        let id = UUID()
        let open = try makeFile(id, "keep/open.parquet")
        let leftover = try makeFile(id, "stale/leftover.parquet")

        S3DownloadCache.prune(keeping: [open], root: root)

        XCTAssertTrue(FileManager.default.fileExists(atPath: open.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: leftover.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: leftover.deletingLastPathComponent().path))
    }

    func testRemoteLocationReadsConnectionBucketAndKeyBackFromTheCachePath() throws {
        let id = UUID()
        let url = try S3DownloadCache.localURL(connectionID: id, bucket: "adl-test", key: "a/b/c.parquet", root: root)

        XCTAssertEqual(
            S3DownloadCache.remoteLocation(for: url, root: root),
            S3ObjectLocation(connectionID: id, bucket: "adl-test", key: "a/b/c.parquet")
        )
        XCTAssertNil(S3DownloadCache.remoteLocation(for: root.appendingPathComponent("not-a-uuid/adl-test/a.parquet"), root: root))
        XCTAssertNil(S3DownloadCache.remoteLocation(for: URL(fileURLWithPath: "/tmp/a.parquet"), root: root))
    }

    func testRemotePathStartsAtTheBucket() throws {
        let url = try S3DownloadCache.localURL(connectionID: UUID(), bucket: "adl-test", key: "a/b.parquet", root: root)
        XCTAssertEqual(S3DownloadCache.remotePath(for: url, root: root), "/adl-test/a/b.parquet")
        XCTAssertNil(S3DownloadCache.remotePath(for: URL(fileURLWithPath: "/tmp/b.parquet"), root: root))
    }

    @MainActor
    func testDocumentWindowTitleShowsTheCloudPathForDownloadedFiles() throws {
        let documents = OpenDocumentsStore()
        let document = Document(sessionIdentifier: UUID(), syntaxOverrideStore: .shared, openDocumentsStore: documents)
        defer { document.close() }

        document.fileURL = try S3DownloadCache.localURL(connectionID: UUID(), bucket: "adl-test", key: "a/b.parquet")
        XCTAssertEqual(document.windowTitle, "/adl-test/a/b.parquet")

        let localURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("notes.md")
        document.fileURL = localURL
        XCTAssertEqual(document.windowTitle, "~/notes.md")
    }

    @MainActor
    func testDownloadedFilesOpenInANonEditableEditor() throws {
        let document = Document(sessionIdentifier: UUID(), syntaxOverrideStore: .shared, openDocumentsStore: OpenDocumentsStore())
        defer { document.close() }

        document.fileURL = try S3DownloadCache.localURL(connectionID: UUID(), bucket: "data", key: "notes.md")
        XCTAssertFalse(document.editorViewController(onFileSystemURLsDropped: { _ in }).isEditable)

        document.fileURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("notes.md")
        XCTAssertTrue(document.editorViewController(onFileSystemURLsDropped: { _ in }).isEditable)
    }

    func testRemoveConnectionDeletesOnlyItsFolder() throws {
        let removed = try makeFile(UUID(), "a.parquet")
        let kept = try makeFile(UUID(), "a.parquet")
        S3DownloadCache.removeConnection(UUID(uuidString: removed.pathComponents[removed.pathComponents.count - 3])!, root: root)
        XCTAssertFalse(FileManager.default.fileExists(atPath: removed.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path))
    }
}

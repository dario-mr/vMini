import XCTest
@testable import vmini

/// Serves canned S3 responses, one per request, and records the requests it saw.
private final class StubS3Protocol: URLProtocol {
    nonisolated(unsafe) static var responses: [String] = []
    nonisolated(unsafe) static var requests: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.append(request)
        let body = Self.responses.isEmpty ? "" : Self.responses.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor
final class CloudStorageListingTests: XCTestCase {
    private let connection = S3Connection(name: "Test", endpoint: "https://s3.example.com", region: "", accessKey: "key")

    override func tearDown() {
        StubS3Protocol.responses = []
        StubS3Protocol.requests = []
        super.tearDown()
    }

    private func makeClient() -> S3Client {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubS3Protocol.self]
        return S3Client(connection: connection, secretKey: "secret", session: URLSession(configuration: configuration))
    }

    func testFolderListingFollowsContinuationTokensIntoFoldersAndFiles() async throws {
        StubS3Protocol.responses = [
            """
            <ListBucketResult>
              <IsTruncated>true</IsTruncated>
              <NextContinuationToken>page/2+</NextContinuationToken>
              <Contents><Key>reports/</Key><Size>0</Size></Contents>
              <Contents><Key>reports/a.parquet</Key><Size>120</Size></Contents>
              <CommonPrefixes><Prefix>reports/2024/</Prefix></CommonPrefixes>
            </ListBucketResult>
            """,
            """
            <ListBucketResult>
              <IsTruncated>false</IsTruncated>
              <Contents><Key>reports/b.csv</Key><Size>7</Size></Contents>
              <CommonPrefixes><Prefix>reports/2025/</Prefix></CommonPrefixes>
            </ListBucketResult>
            """,
        ]
        let folder = CloudStorageNode(connection: connection, bucket: "adl-test", key: "reports/", kind: .folder, title: "reports")

        let children = try await folder.loadChildren(using: makeClient())

        XCTAssertEqual(children.map(\.title), ["2024", "2025", "a.parquet", "b.csv"])
        XCTAssertEqual(children.map(\.kind), [.folder, .folder, .object(size: 120), .object(size: 7)])
        XCTAssertEqual(children.map(\.key), ["reports/2024/", "reports/2025/", "reports/a.parquet", "reports/b.csv"])
        XCTAssertEqual(StubS3Protocol.requests.count, 2)
        let firstQuery = try XCTUnwrap(StubS3Protocol.requests.first?.url?.query)
        XCTAssertFalse(firstQuery.contains("continuation-token"))
        let secondQuery = try XCTUnwrap(StubS3Protocol.requests.last?.url?.query)
        XCTAssertTrue(secondQuery.contains("continuation-token=page%2F2%2B"), secondQuery)
        XCTAssertTrue(secondQuery.contains("prefix=reports%2F"), secondQuery)
    }

    private func makeRevealedTree() -> (CloudStorageOutlineController, NSOutlineView) {
        let outlineView = NSOutlineView()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Column"))
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        let store = S3ConnectionsStore(
            persistence: WorkspacePersistence(userDefaults: UserDefaults(suiteName: "CloudStorageListingTests.\(UUID())")!),
            secrets: S3SecretStore(service: "vmini.tests.\(UUID())")
        )
        let controller = CloudStorageOutlineController(store: store) { [makeClient] _ in makeClient() }
        controller.attach(to: outlineView)
        controller.apply(connections: [connection])
        return (controller, outlineView)
    }

    func testRevealExpandsEachLevelAndSelectsTheObject() async throws {
        StubS3Protocol.responses = [
            "<ListAllMyBucketsResult><Buckets><Bucket><Name>other</Name></Bucket><Bucket><Name>adl-test</Name></Bucket></Buckets></ListAllMyBucketsResult>",
            "<ListBucketResult><CommonPrefixes><Prefix>a/</Prefix></CommonPrefixes><Contents><Key>top.csv</Key><Size>1</Size></Contents></ListBucketResult>",
            "<ListBucketResult><CommonPrefixes><Prefix>a/b/</Prefix></CommonPrefixes></ListBucketResult>",
            "<ListBucketResult><Contents><Key>a/b/c.parquet</Key><Size>9</Size></Contents><Contents><Key>a/b/d.parquet</Key><Size>9</Size></Contents></ListBucketResult>",
        ]
        let (controller, outlineView) = makeRevealedTree()

        await controller.reveal(S3ObjectLocation(connectionID: connection.id, bucket: "adl-test", key: "a/b/c.parquet"))

        let selected = try XCTUnwrap(outlineView.item(atRow: outlineView.selectedRow) as? CloudStorageNode)
        XCTAssertEqual(selected.key, "a/b/c.parquet")
        XCTAssertEqual(selected.bucket, "adl-test")
        XCTAssertEqual(outlineView.level(forRow: outlineView.selectedRow), 4)
        XCTAssertEqual(StubS3Protocol.requests.count, 4)
        XCTAssertTrue(try XCTUnwrap(StubS3Protocol.requests.last?.url?.query).contains("prefix=a%2Fb%2F"))
    }

    func testRevealStopsAtTheDeepestFolderThatStillExists() async throws {
        StubS3Protocol.responses = [
            "<ListAllMyBucketsResult><Buckets><Bucket><Name>adl-test</Name></Bucket></Buckets></ListAllMyBucketsResult>",
            "<ListBucketResult><CommonPrefixes><Prefix>a/</Prefix></CommonPrefixes></ListBucketResult>",
            "<ListBucketResult><Contents><Key>a/other.csv</Key><Size>1</Size></Contents></ListBucketResult>",
        ]
        let (controller, outlineView) = makeRevealedTree()

        await controller.reveal(S3ObjectLocation(connectionID: connection.id, bucket: "adl-test", key: "a/gone/c.parquet"))

        let selected = try XCTUnwrap(outlineView.item(atRow: outlineView.selectedRow) as? CloudStorageNode)
        XCTAssertEqual(selected.key, "a/")
        XCTAssertEqual(StubS3Protocol.requests.count, 3)
    }

    func testConnectionListsBucketsAsChildren() async throws {
        StubS3Protocol.responses = [
            """
            <ListAllMyBucketsResult><Buckets>
              <Bucket><Name>adl-test</Name></Bucket>
              <Bucket><Name>wfm</Name></Bucket>
            </Buckets></ListAllMyBucketsResult>
            """,
        ]
        let root = CloudStorageNode(connection: connection, kind: .connection, title: "Test")

        let children = try await root.loadChildren(using: makeClient())

        XCTAssertEqual(children.map(\.title), ["adl-test", "wfm"])
        XCTAssertEqual(children.map(\.bucket), ["adl-test", "wfm"])
        XCTAssertEqual(children.map(\.kind), [.bucket, .bucket])
        XCTAssertEqual(StubS3Protocol.requests.first?.url?.path, "/")
    }
}

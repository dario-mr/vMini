import Foundation

@MainActor
final class CloudStorageNode {
    enum Kind: Equatable {
        case connection
        case bucket
        case folder
        case object(size: Int64)
        case message
    }

    let connection: S3Connection
    let bucket: String?
    let key: String
    let kind: Kind
    let title: String
    var children: [CloudStorageNode]?
    var isBusy = false
    var loadTask: Task<Void, Never>?

    init(connection: S3Connection, bucket: String? = nil, key: String = "", kind: Kind, title: String) {
        self.connection = connection
        self.bucket = bucket
        self.key = key
        self.kind = kind
        self.title = title
    }

    var isContainer: Bool {
        switch kind {
        case .connection, .bucket, .folder: true
        case .object, .message: false
        }
    }

    func message(_ text: String) -> CloudStorageNode {
        CloudStorageNode(connection: connection, kind: .message, title: text)
    }

    func loadChildren(using client: S3Client) async throws -> [CloudStorageNode] {
        guard let bucket else {
            return try await client.listBuckets().map {
                CloudStorageNode(connection: connection, bucket: $0, kind: .bucket, title: $0)
            }
        }
        let listing = try await client.list(bucket: bucket, prefix: key)
        let folders = listing.prefixes.map {
            CloudStorageNode(connection: connection, bucket: bucket, key: $0, kind: .folder, title: Self.lastComponent(of: $0))
        }
        let objects = listing.objects.map {
            CloudStorageNode(connection: connection, bucket: bucket, key: $0.key, kind: .object(size: $0.size), title: Self.lastComponent(of: $0.key))
        }
        return folders + objects
    }

    private static func lastComponent(of key: String) -> String {
        key.split(separator: "/", omittingEmptySubsequences: true).last.map(String.init) ?? key
    }
}

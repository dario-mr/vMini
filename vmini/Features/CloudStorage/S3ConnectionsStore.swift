import Foundation

@MainActor
final class S3ConnectionsStore {
    static let shared = S3ConnectionsStore(persistence: .shared, secrets: S3SecretStore())

    private let persistence: WorkspacePersistence
    private let secrets: S3SecretStore
    private let observers = Observers<[S3Connection]>()
    private var cachedSecrets: [UUID: String] = [:]
    private(set) var connections: [S3Connection]

    init(persistence: WorkspacePersistence, secrets: S3SecretStore) {
        self.persistence = persistence
        self.secrets = secrets
        connections = persistence.s3ConnectionsData.flatMap { try? JSONDecoder().decode([S3Connection].self, from: $0) } ?? []
    }

    func observe(_ observer: @escaping ([S3Connection]) -> Void) -> ObservationToken {
        observers.add(observer, initialState: connections)
    }

    func secretKey(for connection: S3Connection) -> String {
        if let cached = cachedSecrets[connection.id] { return cached }
        guard let secret = secrets.secret(for: connection.id) else { return "" }
        cachedSecrets[connection.id] = secret
        return secret
    }

    func client(for connection: S3Connection) -> S3Client {
        S3Client(connection: connection, secretKey: secretKey(for: connection))
    }

    func save(_ connection: S3Connection, secretKey: String) throws {
        try secrets.setSecret(secretKey, for: connection.id)
        cachedSecrets[connection.id] = secretKey
        if let index = connections.firstIndex(where: { $0.id == connection.id }) {
            connections[index] = connection
        } else {
            connections.append(connection)
        }
        persist()
    }

    func remove(_ connection: S3Connection) {
        connections.removeAll { $0.id == connection.id }
        secrets.removeSecret(for: connection.id)
        cachedSecrets[connection.id] = nil
        S3DownloadCache.removeConnection(connection.id)
        persist()
    }

    private func persist() {
        persistence.s3ConnectionsData = try? JSONEncoder().encode(connections)
        observers.notify(connections)
    }
}

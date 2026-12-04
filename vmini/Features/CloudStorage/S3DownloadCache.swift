import Foundation

/// Local copies of downloaded objects, kept only while a tab shows them.
enum S3DownloadCache {
    static var defaultRoot: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent(Bundle.main.bundleIdentifier ?? "vmini").appendingPathComponent("CloudStorage", isDirectory: true)
    }

    static func localURL(connectionID: UUID, bucket: String, key: String, root: URL = defaultRoot) throws -> URL {
        let connectionRoot = root.appendingPathComponent(connectionID.uuidString, isDirectory: true).standardizedFileURL
        let url = connectionRoot.appendingPathComponent(bucket, isDirectory: true).appendingPathComponent(key).standardizedFileURL
        // Keys are remote input: a key like "../../x" must not escape the cache folder.
        guard url.path.hasPrefix(connectionRoot.path + "/"), !key.hasSuffix("/") else {
            throw S3Error(message: "Unsupported object key: \(key)")
        }
        return url
    }

    static func download(bucket: String, key: String, client: S3Client) async throws -> URL {
        let destination = try localURL(connectionID: client.connection.id, bucket: bucket, key: key)
        try await client.download(bucket: bucket, key: key, to: destination)
        return destination
    }

    /// "/bucket/key" for a downloaded copy, so titles show where the file lives remotely.
    static func remotePath(for url: URL, root: URL = defaultRoot) -> String? {
        let rootPath = root.standardizedFileURL.path + "/"
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(rootPath) else { return nil }
        let components = path.dropFirst(rootPath.count).split(separator: "/", maxSplits: 1)
        return components.count == 2 ? "/" + components[1] : nil
    }

    /// Deletes a closed tab's file; URLs outside the cache are ignored.
    static func removeFile(at url: URL, root: URL = defaultRoot) {
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(root.standardizedFileURL.path + "/") else { return }
        try? FileManager.default.removeItem(atPath: path)
        removeEmptyDirectories(in: root)
    }

    static func removeConnection(_ id: UUID, root: URL = defaultRoot) {
        try? FileManager.default.removeItem(at: root.appendingPathComponent(id.uuidString, isDirectory: true))
    }

    /// Deletes everything no open tab uses, e.g. files left behind by a crash.
    static func prune(keeping openURLs: [URL], root: URL = defaultRoot) {
        let keptPaths = Set(openURLs.map { $0.standardizedFileURL.path })
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])?
            .compactMap { $0 as? URL } ?? []
        for file in files where (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            if !keptPaths.contains(file.standardizedFileURL.path) {
                try? FileManager.default.removeItem(at: file)
            }
        }
        removeEmptyDirectories(in: root)
    }

    private static func removeEmptyDirectories(in root: URL) {
        let directories = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey])?
            .compactMap { $0 as? URL }
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.path.count > $1.path.count } ?? []
        for directory in directories where (try? FileManager.default.contentsOfDirectory(atPath: directory.path))?.isEmpty == true {
            try? FileManager.default.removeItem(at: directory)
        }
    }
}

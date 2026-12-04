import Foundation

struct S3Error: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct S3Listing: Equatable {
    struct Object: Equatable {
        let key: String
        let size: Int64
    }

    var prefixes: [String] = []
    var objects: [Object] = []
}

struct S3Client {
    let connection: S3Connection
    let secretKey: String
    var session: URLSession = .shared

    func listBuckets() async throws -> [String] {
        let response = try await xml(bucket: nil, key: "", query: [], recordElements: ["Bucket"])
        return (response.records["Bucket"] ?? []).compactMap { $0["Name"] }
    }

    func list(bucket: String, prefix: String) async throws -> S3Listing {
        var listing = S3Listing()
        var continuationToken: String?
        repeat {
            var query = [("delimiter", "/"), ("list-type", "2"), ("prefix", prefix)]
            if let continuationToken { query.append(("continuation-token", continuationToken)) }
            let response = try await xml(bucket: bucket, key: "", query: query, recordElements: ["Contents", "CommonPrefixes"])
            listing.prefixes += (response.records["CommonPrefixes"] ?? []).compactMap { $0["Prefix"] }
            listing.objects += (response.records["Contents"] ?? []).compactMap { fields in
                guard let key = fields["Key"], key != prefix else { return nil }
                return S3Listing.Object(key: key, size: Int64(fields["Size"] ?? "") ?? 0)
            }
            continuationToken = response.values["IsTruncated"] == "true" ? response.values["NextContinuationToken"] : nil
        } while continuationToken != nil
        return listing
    }

    func download(bucket: String, key: String, to destination: URL) async throws {
        let (temporaryURL, response) = try await session.download(for: try request(bucket: bucket, key: key, query: []))
        defer { try? FileManager.default.removeItem(at: temporaryURL) }
        try Self.validate(response, body: { (try? Data(contentsOf: temporaryURL)) ?? Data() })
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        _ = try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
    }

    func request(bucket: String?, key: String, query: [(String, String)]) throws -> URLRequest {
        guard let endpointURL = connection.endpointURL,
              var components = URLComponents(url: endpointURL, resolvingAgainstBaseURL: false) else {
            throw S3Error(message: "Invalid endpoint URL")
        }
        let basePath = components.percentEncodedPath.hasSuffix("/") ? String(components.percentEncodedPath.dropLast()) : components.percentEncodedPath
        let objectPath = [bucket, key.isEmpty ? nil : key].compactMap { $0 }
            .map { S3RequestSigner.encode($0, keepingSlashes: true) }
            .joined(separator: "/")
        components.percentEncodedPath = basePath + "/" + objectPath
        components.percentEncodedQueryItems = query.isEmpty ? nil : query.map {
            URLQueryItem(name: S3RequestSigner.encode($0.0), value: S3RequestSigner.encode($0.1))
        }
        guard let url = components.url else { throw S3Error(message: "Invalid endpoint URL") }
        var request = URLRequest(url: url)
        S3RequestSigner(accessKey: connection.accessKey, secretKey: secretKey, region: connection.signingRegion).sign(&request)
        return request
    }

    private func xml(bucket: String?, key: String, query: [(String, String)], recordElements: Set<String>) async throws -> S3XMLResponse {
        let (data, response) = try await session.data(for: try request(bucket: bucket, key: key, query: query))
        try Self.validate(response, body: { data })
        return try S3XMLResponse(data: data, recordElements: recordElements)
    }

    private static func validate(_ response: URLResponse, body: () -> Data) throws {
        guard let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) else { return }
        let error = try? S3XMLResponse(data: body(), recordElements: [])
        let detail = error?.values["Message"].flatMap { $0.isEmpty ? nil : $0 } ?? error?.values["Code"]
        throw S3Error(message: "Storage request failed (HTTP \(status))" + (detail.map { ": \($0)" } ?? ""))
    }
}

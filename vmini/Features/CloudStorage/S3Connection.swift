import Foundation

struct S3Connection: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var endpoint: String
    var region: String
    var accessKey: String

    var endpointURL: URL? {
        guard let url = URL(string: endpoint.trimmingCharacters(in: .whitespaces)), url.scheme != nil, url.host != nil else { return nil }
        return url
    }

    var signingRegion: String {
        let trimmed = region.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "us-east-1" : trimmed
    }
}

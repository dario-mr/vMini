import CryptoKit
import Foundation

/// AWS Signature Version 4 for bodiless S3 requests.
struct S3RequestSigner {
    static let emptyPayloadHash = SHA256.hash(data: Data()).hexString

    let accessKey: String
    let secretKey: String
    let region: String

    func sign(_ request: inout URLRequest, date: Date = Date()) {
        guard let url = request.url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false), let host = url.host else { return }
        let amzDate = Self.timestamp(date, format: "yyyyMMdd'T'HHmmss'Z'")
        let day = String(amzDate.prefix(8))
        request.setValue(amzDate, forHTTPHeaderField: "x-amz-date")
        request.setValue(Self.emptyPayloadHash, forHTTPHeaderField: "x-amz-content-sha256")

        var headers = [String: String]()
        for (name, value) in request.allHTTPHeaderFields ?? [:] {
            headers[name.lowercased()] = value.trimmingCharacters(in: .whitespaces)
        }
        headers["host"] = url.port.map { "\(host):\($0)" } ?? host
        let signedHeaders = headers.keys.sorted()

        let path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        let queryItems: [(name: String, value: String)] = (components.percentEncodedQueryItems ?? []).map { ($0.name, $0.value ?? "") }
        let query = queryItems
            .sorted { (lhs, rhs) -> Bool in lhs.name == rhs.name ? lhs.value < rhs.value : lhs.name < rhs.name }
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "&")
        let canonicalRequest = [
            request.httpMethod ?? "GET",
            path,
            query,
            signedHeaders.map { "\($0):\(headers[$0]!)\n" }.joined(),
            signedHeaders.joined(separator: ";"),
            Self.emptyPayloadHash,
        ].joined(separator: "\n")

        let scope = "\(day)/\(region)/s3/aws4_request"
        let stringToSign = ["AWS4-HMAC-SHA256", amzDate, scope, SHA256.hash(data: Data(canonicalRequest.utf8)).hexString].joined(separator: "\n")
        var key = SymmetricKey(data: Data("AWS4\(secretKey)".utf8))
        for part in [day, region, "s3", "aws4_request"] {
            key = SymmetricKey(data: Data(HMAC<SHA256>.authenticationCode(for: Data(part.utf8), using: key)))
        }
        let signature = Data(HMAC<SHA256>.authenticationCode(for: Data(stringToSign.utf8), using: key)).hexString
        request.setValue(
            "AWS4-HMAC-SHA256 Credential=\(accessKey)/\(scope), SignedHeaders=\(signedHeaders.joined(separator: ";")), Signature=\(signature)",
            forHTTPHeaderField: "Authorization"
        )
    }

    /// RFC 3986 encoding as SigV4 requires; slashes survive only in object key paths.
    static func encode(_ value: String, keepingSlashes: Bool = false) -> String {
        var allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        if keepingSlashes { allowed.insert("/") }
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func timestamp(_ date: Date, format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

private extension Sequence where Element == UInt8 {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}

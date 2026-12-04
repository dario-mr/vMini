import XCTest
@testable import vmini

final class S3ClientTests: XCTestCase {
    private let signer = S3RequestSigner(
        accessKey: "AKIAIOSFODNN7EXAMPLE",
        secretKey: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
        region: "us-east-1"
    )
    private let date = Date(timeIntervalSince1970: 1_369_353_600) // 2013-05-24T00:00:00Z

    func testSignsGetObjectLikeAWSExample() throws {
        var request = URLRequest(url: try XCTUnwrap(URL(string: "https://examplebucket.s3.amazonaws.com/test.txt")))
        request.setValue("bytes=0-9", forHTTPHeaderField: "Range")
        signer.sign(&request, date: date)
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "Authorization"),
            "AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request, "
                + "SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, "
                + "Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41"
        )
    }

    func testSignsSortedQueryLikeAWSListObjectsExample() throws {
        var request = URLRequest(url: try XCTUnwrap(URL(string: "https://examplebucket.s3.amazonaws.com/?prefix=J&max-keys=2")))
        signer.sign(&request, date: date)
        XCTAssertTrue(request.value(forHTTPHeaderField: "Authorization")?
            .hasSuffix("Signature=34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7") == true)
    }

    func testBuildsPathStyleURLWithEncodedKeyAndQuery() throws {
        let client = S3Client(
            connection: S3Connection(name: "test", endpoint: "https://object.storage.example/", region: "", accessKey: "key"),
            secretKey: "secret"
        )
        let request = try client.request(bucket: "data", key: "year=2024/part 1.parquet", query: [("prefix", "a/b c")])
        XCTAssertEqual(request.url?.absoluteString, "https://object.storage.example/data/year%3D2024/part%201.parquet?prefix=a%2Fb%20c")
        XCTAssertTrue(request.value(forHTTPHeaderField: "Authorization")?.contains("/us-east-1/s3/aws4_request") == true)
    }

    func testParsesListObjectsResponse() throws {
        let xml = """
        <ListBucketResult><IsTruncated>true</IsTruncated><NextContinuationToken>abc</NextContinuationToken>
        <Contents><Key>dir/a.parquet</Key><Size>42</Size></Contents>
        <CommonPrefixes><Prefix>dir/sub/</Prefix></CommonPrefixes></ListBucketResult>
        """
        let response = try S3XMLResponse(data: Data(xml.utf8), recordElements: ["Contents", "CommonPrefixes"])
        XCTAssertEqual(response.values["NextContinuationToken"], "abc")
        XCTAssertEqual(response.records["Contents"]?.first?["Size"], "42")
        XCTAssertEqual(response.records["CommonPrefixes"]?.first?["Prefix"], "dir/sub/")
    }
}

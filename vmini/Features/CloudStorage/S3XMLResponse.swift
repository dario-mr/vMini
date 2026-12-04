import Foundation

/// Flattens an S3 XML response into repeated records (e.g. `Contents`) and top-level values (e.g. `IsTruncated`).
final class S3XMLResponse: NSObject, XMLParserDelegate {
    private(set) var records: [String: [[String: String]]] = [:]
    private(set) var values: [String: String] = [:]

    private let recordElements: Set<String>
    private var currentRecord: (name: String, fields: [String: String])?
    private var text = ""

    init(data: Data, recordElements: Set<String>) throws {
        self.recordElements = recordElements
        super.init()
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse() else {
            throw parser.parserError ?? S3Error(message: "Invalid response from storage")
        }
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        if recordElements.contains(elementName) {
            currentRecord = (elementName, [:])
        }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        if let record = currentRecord, record.name == elementName {
            records[elementName, default: []].append(record.fields)
            currentRecord = nil
        } else if currentRecord != nil {
            currentRecord?.fields[elementName] = text
        } else {
            values[elementName] = text
        }
        text = ""
    }
}

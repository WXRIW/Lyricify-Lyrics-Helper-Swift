import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import LyricifyLyricsHelper

/// Expected values are fresh observations of the pinned, unmodified C# source;
/// these tests intentionally do not use the iOS display projection as an oracle.
final class ProviderReferenceParityTests: XCTestCase {
    private func observations() throws -> JSONValue {
        let root = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        return try JSONValue.parse(Data(contentsOf: root.appendingPathComponent("ProviderReference/observations.json")))
    }
    func testQRCXMLAgainstCSharp() throws {
        for row in try observations()["qrc"].arrayValue ?? [] {
            let name = try XCTUnwrap(row["element"].stringValue)
            let tree = try QrcXMLUtils.create(XCTUnwrap(row["input"].stringValue))
            let node = try XCTUnwrap(tree.descendants.first { $0.name == name })
            let value = row["attribute"].stringValue.map { node.attributes[$0] } ?? node.text
            XCTAssertEqual(value, row["value"].stringValue, row["id"].stringValue ?? "QRC")
        }
    }
    func testAppleNormalizationAgainstCSharp() throws {
        for row in try observations()["apple"].arrayValue ?? [] {
            XCTAssertEqual(AppleMusicAPI.rawTTML(in: row["input"]), row["value"].stringValue,
                           row["id"].stringValue ?? "Apple")
        }
    }
    func testQQSourceAPIAgainstCSharp() async throws {
        for row in try observations()["qq"].arrayValue ?? [] {
            let input = try XCTUnwrap(row["input"].stringValue)
            let api = QQMusicAPI(transport: ProviderReferenceTransport(raw: input))
            let result = try await api.getLyrics(id: "synthetic")
            let context = row["id"].stringValue ?? "QQ"
            if row["value"].isNull { XCTAssertNil(result, context) }
            else {
                let actual = try XCTUnwrap(result, context)
                XCTAssertEqual(actual.lyrics, row["value"]["Lyrics"].stringValue, context)
                XCTAssertEqual(actual.translation, row["value"]["Trans"].stringValue, context)
                XCTAssertEqual(actual.pronunciation, "", "C# QqLyricsResponse exposes only Lyrics/Trans")
                XCTAssertEqual(actual.rawXML, input)
            }
        }
    }
}
private struct ProviderReferenceTransport: HTTPTransport {
    var raw: String
    func send(_ request: URLRequest) async throws -> HTTPResponse { HTTPResponse(data: Data(raw.utf8)) }
}

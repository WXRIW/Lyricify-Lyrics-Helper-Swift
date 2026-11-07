import Foundation
import XCTest
@testable import LyricifyLyricsHelper

/// Fixed C# AppleMusic/Response.cs NormalizeTtml, lines 82–115. These are
/// source-derived cases for the original first-song/first-syllable contract.
final class AppleMusicNormalizationParityTests: XCTestCase {
    private let timed = "  <tt><body><p begin=\"1s\" end=\"2s\">Source</p></body></tt>  "

    func testLocalizationIsAuthoritativeAndOnlyWhitespaceFallsBackToPlainField() {
        XCTAssertEqual(AppleMusicAPI.rawTTML(in: container(["ttmlLocalizations": .string(timed), "ttml": "unused"])), timed)
        XCTAssertEqual(AppleMusicAPI.rawTTML(in: container(["ttmlLocalizations": " \n\t", "ttml": .string(timed)])), timed)
        XCTAssertNil(AppleMusicAPI.rawTTML(in: container(["ttmlLocalizations": "<tt>Untimed localization</tt>", "ttml": .string(timed)])))
        XCTAssertNil(AppleMusicAPI.rawTTML(in: container(["ttml": "<tt begin=\"1s\">No end</tt>"])))
        XCTAssertNil(AppleMusicAPI.rawTTML(in: container(["ttml": "<tt end=\"2s\">No begin</tt>"])))
        XCTAssertNil(AppleMusicAPI.rawTTML(in: container(["ttml": "<tt BEGIN=\"1s\" END=\"2s\">Different case</tt>"])))
    }

    func testNormalizationDoesNotSearchOtherSongsRecordsOrContainerKinds() {
        let good = container(["ttml": .string(timed)])["data"][0]
        let bad = container(["ttml": "<tt>Untimed first record</tt>"])["data"][0]
        XCTAssertNil(AppleMusicAPI.rawTTML(in: ["data": [bad, good]]))
        var multipleRecords = bad
        multipleRecords["relationships"]["syllable-lyrics"]["data"] = [
            ["attributes": ["ttml": "<tt>Untimed first record</tt>"]],
            ["attributes": ["ttml": .string(timed)]]
        ]
        XCTAssertNil(AppleMusicAPI.rawTTML(in: ["data": [multipleRecords]]))
        let unsupportedContainers: [JSONValue] = [
            ["data": [["relationships": ["lyrics": ["data": [["attributes": ["ttml": .string(timed)]]]]]]]],
            ["data": [["attributes": ["ttml": .string(timed)]]]],
            ["ttml": .string(timed)]
        ]
        for response in unsupportedContainers {
            XCTAssertNil(AppleMusicAPI.rawTTML(in: response))
        }
    }

    func testStandardResponseWritesNormalizedValueAndRawContainerRemainsAvailable() async throws {
        var raw = container(["ttmlLocalizations": "<tt>Untimed localization</tt>", "ttml": .string(timed)])
        raw["ttml"] = .string(timed)
        raw["extra"] = true
        let transport = AppleNormalizationQueue([HTTPResponse(data: try raw.encoded()), HTTPResponse(data: try raw.encoded())])
        let api = AppleMusicAPI(transport: transport, mediaUserToken: "synthetic-user", accessToken: jwt())
        try await api.setStorefrontCache("cn", language: "zh-Hans-CN")
        let normalized = try await api.getLyrics(songID: "123")
        XCTAssertTrue(normalized["ttml"].isNull, "C# NormalizeTtml starts with a null property, regardless of an unrelated source root field")
        XCTAssertEqual(normalized["data"], raw["data"])
        XCTAssertEqual(normalized["extra"], .bool(true))
        let untouched = try await api.getLyricsContainer(songID: "123", locale: "zh-hans-cn", pronunciationScript: nil)
        XCTAssertEqual(untouched, raw)
    }

    private func container(_ attributes: JSONValue) -> JSONValue {
        ["data": [["relationships": ["syllable-lyrics": ["data": [["attributes": attributes]]]]]]]
    }
    private func jwt() -> String {
        func encode(_ text: String) -> String {
            Data(text.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        }
        return encode(#"{"alg":"none"}"#) + "." + encode(#"{"exp":4102444800}"#) + ".synthetic"
    }
}

private actor AppleNormalizationQueue: HTTPTransport {
    private var responses: [HTTPResponse]
    init(_ responses: [HTTPResponse]) { self.responses = responses }
    func send(_ request: URLRequest) async throws -> HTTPResponse {
        guard !responses.isEmpty else { throw WebAPIError.invalidResponse("Unexpected normalization test request") }
        return responses.removeFirst()
    }
}

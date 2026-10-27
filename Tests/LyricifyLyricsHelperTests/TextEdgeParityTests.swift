import Foundation
import XCTest
@testable import LyricifyLyricsHelper

final class TextEdgeParityTests: XCTestCase {
    func testLrcEdges() throws { try compare("Lrc") }
    func testLyricifyLinesEdges() throws { try compare("LyricifyLines") }
    func testQrcEdges() throws { try compare("Qrc") }
    func testLyricifySyllableEdges() throws { try compare("LyricifySyllable") }
    func testKrcEdges() throws { try compare("Krc") }
    func testYrcEdges() throws { try compare("Yrc") }
    func testSpotifyEdges() throws { try compare("Spotify") }
    func testMusixmatchEdges() throws { try compare("Musixmatch") }

    func testMissingJSONWordTextIsRejectedExplicitly() throws {
        for input in [#"{"lyrics":{"syncType":"LINE_SYNCED","lines":[{"startTimeMs":"1"}]}}"#,
                      #"{"lyrics":{"syncType":"LINE_SYNCED","lines":[{"startTimeMs":"1","words":null}]}}"#] {
            XCTAssertThrowsError(try SpotifyParser.parse(input)) { error in
                XCTAssertEqual(error as? LyricsDecodingError, .invalidFormat("Spotify words are missing"))
            }
        }
        let input = #"{"message":{"body":{"macro_calls":{"track.richsync.get":{"message":{"header":{"status_code":200},"body":{"richsync":{"richsync_body":"[{\"ts\":1,\"te\":2,\"l\":[{\"o\":0}]}]"}}}}}}}}"#
        XCTAssertThrowsError(try MusixmatchParser.parse(input)) { error in
            XCTAssertEqual(error as? LyricsDecodingError, .invalidFormat("Musixmatch word text is missing"))
        }
    }
    func testImplicitBackgroundAtEOFUsesSafeBounds() throws {
        let result = try LyricifySyllableParser.parse("[0]North(1000,100)\n[0](Star)(1100,100)")
        XCTAssertEqual(result.lines?.count, 1)
        XCTAssertEqual(result.lines?.first?.subLine?.text, "(Star)")
    }
    func testCreditsWireModelRetainsFieldsAndRoundTrips() throws {
        let value = try JSONDecoder().decode(CreditsInfo.self, from: Data(#"{"t":"12","c":[{"tx":"North","li":"image","or":"uri"}]}"#.utf8))
        XCTAssertEqual(value.timestamp, 12)
        XCTAssertEqual(value.credits?.first, .init(text: "North", image: "image", orpheus: "uri"))
        XCTAssertEqual(try JSONDecoder().decode(CreditsInfo.self, from: JSONEncoder().encode(value)), value)
    }

    private func compare(_ typeName: String) throws {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("TextEdges")
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("expected.json"))) as! [String: Any]
        for item in root["cases"] as! [[String: Any]] where item["rawType"] as? String == typeName {
            let id = item["id"] as! String
            // These C# observations remain checked in and are tested above as
            // explicit Swift safety/model differences, not edited to pass.
            if ["spotify-missing-words", "spotify-null-words", "musix-rich-missing-char", "lys-implicit-bg-eof"].contains(id) { continue }
            let input = try String(contentsOf: folder.appendingPathComponent(item["input"] as! String), encoding: .utf8)
            let type = try XCTUnwrap(TypeHelper.tryParseRawType(typeName))
            for (operation, observation) in item["observations"] as! [String: [String: Any]] {
                do {
                    let actual: Any
                    switch operation {
                    case "only" where type == .lrc: actual = TextEdgeDTO.lines(try LrcParser.parseLyrics(input).map(Line.line))
                    case "only" where type == .yrc: actual = TextEdgeDTO.lines(try YrcParser.parseLyrics(input))
                    case "only" where type == .krc: actual = TextEdgeDTO.lines(try KrcParser.parseLyrics(input))
                    case "body": actual = TextEdgeDTO.lines(try YrcParser.parseOnlyLyrics(input))
                    case "ignoreSyllable": actual = TextEdgeDTO.data(try MusixmatchParser.parse(input, ignoreSyllable: true))
                    default: actual = TextEdgeDTO.data(try ParseHelper.parseLyrics(input, rawType: type))
                    }
                    guard observation["status"] as? String == "value" else {
                        XCTFail("\(id).\(operation): C# threw \(observation["errorType"] ?? "unknown"), Swift returned \(actual)"); continue
                    }
                    if let difference = ReferenceDTO.difference(actual, observation["value"]!, path: id + "." + operation) { XCTFail(difference) }
                } catch {
                    if observation["status"] as? String != "error" { XCTFail("\(id).\(operation): Swift threw \(error), C# returned a value") }
                }
            }
        }
    }
}

private enum TextEdgeDTO {
    static func data(_ value: LyricsData?) -> Any {
        guard let value else { return NSNull() }
        let reference = ReferenceDTO.data(value) as! [String: Any]
        let file = reference["file"] as? [String: Any]
        let track = reference["trackMetadata"] as? [String: Any]
        let additional = file?["additionalInfo"] as? [String: Any]
        return ["fileType": ReferenceDTO.null((file?["type"] as? [String: Any])?["name"]), "syncType": ReferenceDTO.null((file?["syncType"] as? [String: Any])?["name"]),
            "additionalInfo": ReferenceDTO.null(additional?["properties"]), "trackMetadata": ReferenceDTO.null(track?["properties"]), "writers": ReferenceDTO.null(value.writers), "lines": ReferenceDTO.null(value.lines.map(lines))]
    }
    static func lines(_ values: [Line]) -> [[String: Any]] { values.map(line) }
    static func line(_ value: Line) -> [String: Any] {
        let reference = ReferenceDTO.line(value)
        return ["type": reference["type"]!, "text": value.text, "startTime": ReferenceDTO.null(value.startTime), "endTime": ReferenceDTO.null(value.endTime), "alignment": value.alignment.rawValue,
            "syllables": value.isSyllable ? value.syllables.map { ["text": $0.text, "startTime": $0.startTime, "endTime": $0.endTime] } : NSNull(),
            "subLine": ReferenceDTO.null(value.subLine.map(line)), "translations": value.isFull ? value.translations : NSNull()]
    }
}

import Foundation
import XCTest
@testable import LyricifyLyricsHelper

final class DetailedProjectionTests: XCTestCase {
    private func fixture(_ name: String) throws -> String {
        let root = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        return try String(contentsOf: root.appendingPathComponent("TTMLReference/Inputs/" + name + ".ttml"), encoding: .utf8)
    }
    func testSingleDecodeProjectionsMatchIndependentParsers() throws {
        let root = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let folder = root.appendingPathComponent("TTMLReference/Inputs")
        var inputs = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "ttml" && $0.lastPathComponent != "non-tt-root.ttml" }
            .map { try String(contentsOf: $0, encoding: .utf8) }
        // Namespaces, entity callback boundaries, ignored nodes, CDATA boundaries,
        // and UTF-16 source ranges all survive the shared-reader projection.
        inputs.append("""
        <t:tt xmlns:t="http://www.w3.org/ns/ttml" xmlns:i="http://music.apple.com/lyric-ttml-internal" xmlns:m="http://www.w3.org/ns/ttml#metadata" xml:lang="ja">
        <t:head><t:metadata><i:transliterations><i:transliteration xml:lang="ja-Latn"><i:text for="l"><t:span begin="0s" end="1s">a<![CDATA[ ]]><!-- split --> b&amp;c</t:span></i:text></i:transliteration></i:transliterations></t:metadata></t:head>
        <t:body><t:div><t:p i:key="l" begin="0s" end="1s">a<!-- ignored --> <?data ignored?><t:span begin="0s" end="1s">😀é<![CDATA[ x]]>y&amp;z</t:span></t:p></t:div></t:body></t:tt>
        """)
        inputs.append("\u{feff}\r\n<tt xmlns='http://www.w3.org/ns/ttml'><body><p begin='0s'> text </p></body></tt>\r\n")
        for (index, input) in inputs.enumerated() {
            let detailed = try ParseHelper.parseDetailed(input, rawType: .ttml)
            var messages: [String] = []
            let canonical = TtmlParser.parse(input, diagnostic: { messages.append($0) })
            XCTAssertEqual(detailed.lyrics, canonical, "canonical \(index)")
            XCTAssertEqual(detailed.diagnostics.map(\.message), messages, "diagnostics \(index)")
            XCTAssertEqual(detailed.source, try ParseHelper.parseSource(input, format: .ttml), "source \(index)")
            XCTAssertEqual(detailed.sourceInfo.xml, LyricsSourceXMLNode(try LyricsXMLTree.parse(input)), "raw XML \(index)")
            XCTAssertEqual(detailed.sourceInfo.originalText.utf16.map { $0 }, input.utf16.map { $0 })
        }
    }
    func testVersionedRoundTripLegacyAndFutureCacheHandling() throws {
        let result = try ParseHelper.parseDetailed(fixture("pronunciation-reversed-fallback"), rawType: .ttml)
        let bytes = try JSONEncoder().encode(result)
        var object = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        XCTAssertEqual(object["schemaVersion"] as? Int, 1)
        XCTAssertFalse(result.diagnostics.isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(LyricsParseResult.self, from: bytes), result)
        object.removeValue(forKey: "schemaVersion"); object.removeValue(forKey: "diagnostics")
        let legacy = try JSONDecoder().decode(LyricsParseResult.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(legacy.schemaVersion, 1)
        XCTAssertEqual(legacy.diagnostics, [])
        XCTAssertEqual(legacy.lyrics, result.lyrics)
        XCTAssertEqual(legacy.source, result.source)
        XCTAssertEqual(legacy.sourceInfo, result.sourceInfo)
        for version in [0, 2] {
            object["schemaVersion"] = version
            XCTAssertThrowsError(try JSONDecoder().decode(LyricsParseResult.self, from: JSONSerialization.data(withJSONObject: object))) { error in
                guard case DecodingError.dataCorrupted = error else { return XCTFail("Unexpected error: \(error)") }
            }
        }
    }
    func testDiagnosticCodesCarryDecisionContext() throws {
        let input = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:i="http://music.apple.com/lyric-ttml-internal"><head><metadata><i:transliterations>
        <i:transliteration xml:lang="ja-Latn"><i:text for="missing">unknown</i:text><i:text for="l"><span begin="bad" end="2s">a</span><span begin="1s" end="2s">b</span></i:text></i:transliteration>
        <i:unknown/></i:transliterations></metadata></head><body><p i:key="l" begin="0s" end="2s"><span begin="0s" end="1s">甲</span><span begin="1s" end="2s">乙</span></p></body></tt>
        """
        let result = try ParseHelper.parseDetailed(input, rawType: .ttml)
        XCTAssertEqual(result.diagnostics.map(\.code), [.unknownLineKey, .invalidPronunciationInterval, .unassignedPronunciation, .unsupportedPronunciationTrack])
        XCTAssertEqual(result.diagnostics[0].lineKey, "missing")
        XCTAssertEqual(result.diagnostics[0].language, "ja-Latn")
        XCTAssertEqual(result.diagnostics[1].lineKey, "l")
        XCTAssertEqual(result.diagnostics[1].elementName, "{http://www.w3.org/ns/ttml}span")
        XCTAssertTrue(result.diagnostics.allSatisfy { $0.origin == .canonical && $0.severity == .warning })
        XCTAssertTrue(result.sourceInfo.xml?.text.contains("unknown") == true)
    }
    func testDetailedSourceLimitsAndCanonicalFailureRemainDistinct() throws {
        let large = "<tt xmlns='http://www.w3.org/ns/ttml'>" + String(repeating: " ", count: 4 * 1024 * 1024) + "<p begin='0s'>x</p></tt>"
        let result = try ParseHelper.parseDetailed(large, rawType: .ttml)
        XCTAssertEqual(result.lyrics?.lines, [])
        XCTAssertEqual(result.source.lines.map(\.text), ["x"])
        XCTAssertEqual(result.diagnostics.map(\.code), [.resourceLimit])
        XCTAssertEqual(result.diagnostics.first?.severity, .error)
        func nested(_ depth: Int) -> String { "<tt>" + String(repeating: "<div>", count: depth - 2) + "<p begin='0s'>x</p>" + String(repeating: "</div>", count: depth - 2) + "</tt>" }
        XCTAssertNoThrow(try ParseHelper.parseDetailed(nested(127), rawType: .ttml))
        XCTAssertThrowsError(try ParseHelper.parseDetailed(nested(128), rawType: .ttml))
        XCTAssertThrowsError(try ParseHelper.parseDetailed("<tt><p begin='0s'><![CDATA[<!DOCTYPE literal]]></p></tt>", rawType: .ttml))
        XCTAssertThrowsError(try ParseHelper.parseDetailed("<tt><p></tt>", rawType: .ttml))
    }
}

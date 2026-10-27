import Foundation
import XCTest
@testable import LyricifyLyricsHelper

final class YrcSourceStandardizationTests: XCTestCase {
    func testRawPiecesMatchTheExistingCSharpOptimizationOracle() throws {
        let root = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("Helpers/expected.json"))) as! [String: Any]
        for sample in object["optimizations"] as! [[String: Any]] where sample["operation"] as? String == "yrc" {
            var pieces = (sample["input"] as! [String]).enumerated().map { ($0.element, Double($0.offset) / 10, Double($0.offset + 1) / 10) }
            Yrc.standardizeYrcLyrics(&pieces)
            let expected = (sample["value"] as! [String: Any])["syllables"] as! [[String: Any]]
            XCTAssertEqual(pieces.map(\.0), expected.map { $0["text"] as! String })
            XCTAssertEqual(pieces.map { Int(($0.1 * 1000).rounded()) }, expected.map { $0["startTime"] as! Int })
            XCTAssertEqual(pieces.map { Int(($0.2 * 1000).rounded()) }, expected.map { $0["endTime"] as! Int })
        }
    }

    func testSourceParsingOptsInBeforeWordGroupingAndRebuildsRanges() throws {
        let raw = "[1000,2500](1000,100,0) (1100,400,0)Hel(1500,350,0)lo(1850,50,0) (1900,100,0)世(2000,100,0)界(2100,60,0)!(2160,20,0) "
        let original = try SourceLyricsParser.parse(string: raw, format: .yrc)
        let optimized = try SourceLyricsParser.parseUnnormalized(string: raw, format: .yrc, standardizeYrc: true)
        XCTAssertEqual(original.lines[0].text, " Hello 世界!")
        XCTAssertEqual(original.lines[0].words.flatMap(\.syllables).map(\.text), [" ", "Hel", "lo", " ", "世", "界", "!"])
        XCTAssertEqual(optimized.id, original.id, "The document still identifies the original source")
        let line = optimized.lines[0]
        XCTAssertEqual(line.text, "Hello 世界!")
        XCTAssertEqual(line.words.map(\.text), ["Hello ", "世", "界!"])
        let leaves = line.words.flatMap(\.syllables)
        XCTAssertEqual(leaves.map(\.text), ["Hel", "lo ", "世", "界!"])
        XCTAssertEqual(leaves.map(\.start), [1.1, 1.5, 1.9, 2])
        XCTAssertEqual(leaves.map(\.end), [1.5, 1.85, 2, 2.1], "Removed punctuation must not extend its preceding leaf")
        XCTAssertEqual(leaves.map { $0.range.location }, [0, 3, 6, 7])
        XCTAssertEqual(leaves.map { $0.range.length }, [3, 3, 1, 2])
        XCTAssertEqual(line.start, 1.1)
        XCTAssertEqual(line.end, 2.1)
    }

    func testTrailingEmptyLeafDoesNotChangeUpstreamCleanupOrder() throws {
        // Upstream strips trailing spaces before removing empty leaves.
        let raw = "[0,300](0,100,0)a(100,100,0) (200,100,0)"
        let optimized = try SourceLyricsParser.parseUnnormalized(string: raw, format: .yrc, standardizeYrc: true)
        XCTAssertEqual(optimized.lines[0].text, "a ")
        XCTAssertEqual(optimized.lines[0].words[0].syllables.map(\.text), ["a "])
        XCTAssertEqual(optimized.lines[0].end, 0.1)
    }

    func testRepeatedTrailingSpacesAreRemovedBeforeEmptyLeavesInEveryRow() throws {
        let first = "[0,500](0,100,0)a(100,100,0) (200,100,0) "
        for input in [first, first + "\n[1000,100](1000,100,0)b"] {
            let document = try SourceLyricsParser.parseUnnormalized(string: input, format: .yrc, standardizeYrc: true)
            XCTAssertEqual(document.lines[0].text, "a")
            XCTAssertEqual(document.lines[0].words.flatMap(\.syllables).map(\.text), ["a"])
            XCTAssertEqual(document.lines[0].end, 0.1)
        }
    }

    func testAuxiliaryMatchingUsesTheClockBeforeLeadingSpacesAreRemoved() throws {
        let main = "[1000,2000](1000,1000,0) (2000,1000,0)词"
        let bytes = try JSONSerialization.data(withJSONObject: ["yrc": ["lyric": main],
            "ytlrc": ["lyric": "[00:01]Translation"], "yromalrc": ["lyric": "[00:01]cí"]])
        let document = try SourceLyricsParser.parseUnnormalized(string: String(decoding: bytes, as: UTF8.self), standardizeYrc: true)
        XCTAssertEqual(document.lines[0].text, "词")
        XCTAssertEqual(document.lines[0].start, 2)
        XCTAssertEqual(document.lines[0].words.flatMap(\.syllables).map(\.start), [2])
        XCTAssertEqual(document.lines[0].translation, "Translation")
        XCTAssertEqual(document.lines[0].romanization, "cí")
    }

    func testUTF16PunctuationAndSourceWhitespaceRules() {
        let texts = ["甲", ",\u{0301}", "乙", "，", "  ", "\t", "丙", "...", "丁", "! ", " "]
        var pieces = texts.enumerated().map { ($0.element, Double($0.offset), Double($0.offset + 1)) }
        Yrc.standardizeYrcLyrics(&pieces)
        XCTAssertEqual(pieces.map(\.0), ["甲,\u{0301}", "乙", "，", "  ", "\t", "丙", "...", "丁! "])
        XCTAssertEqual(pieces.map(\.1), [0, 2, 3, 4, 5, 6, 7, 8])
        XCTAssertEqual(pieces.map(\.2), [1, 3, 4, 5, 6, 7, 8, 9])
        var line = Line.syllable(.init(syllables: texts.enumerated().map {
            .syllable(.init(text: $0.element, startTime: $0.offset * 100, endTime: ($0.offset + 1) * 100))
        }))
        Yrc.standardizeYrcLyrics(&line)
        XCTAssertEqual(line.syllables.map(\.text), pieces.map(\.0))
    }

    func testJSONEnvelopeForwardsOptInAndRetainsAuxiliaryText() throws {
        let text = "[1000,2000](1000,500,0)原(1500,400,0)文(1900,100,0)!"
        let bytes = try JSONSerialization.data(withJSONObject: ["yrc": ["lyric": text],
            "ytlrc": ["lyric": "[00:01]Translation"], "yromalrc": ["lyric": "[00:01]yuán  wén"]])
        let json = String(decoding: bytes, as: UTF8.self)
        for format in [SourceLyricsFormat.auto, .yrc] {
            let document = try SourceLyricsParser.parseUnnormalized(string: json, format: format, standardizeYrc: true)
            XCTAssertEqual(document.lines[0].words.flatMap(\.syllables).map(\.text), ["原", "文!"])
            XCTAssertEqual(document.lines[0].translation, "Translation")
            XCTAssertEqual(document.lines[0].romanization, "yuán  wén")
        }
        XCTAssertEqual(try SourceLyricsParser.parse(string: json).lines[0].words.flatMap(\.syllables).map(\.text), ["原", "文", "!"])
    }

    func testAllRemovedLeavesKeepTheirProviderRowAndHeaderTime() throws {
        for raw in ["[3000,1000](3000,1000,0) ", "[3000,1000](3000,1000,0)"] {
            let document = try SourceLyricsParser.parseUnnormalized(string: raw, format: .yrc, standardizeYrc: true)
            XCTAssertEqual(document.lines.count, 1)
            XCTAssertEqual(document.lines[0].text, "")
            XCTAssertTrue(document.lines[0].words.isEmpty)
            XCTAssertEqual(document.lines[0].start, 3)
            XCTAssertEqual(document.lines[0].end, 4)
        }
        var empty: [(String, Double, Double)] = []
        Yrc.standardizeYrcLyrics(&empty)
        XCTAssertTrue(empty.isEmpty)
    }

    func testOptInDoesNotAlterOtherSourceFormats() throws {
        for (format, raw) in [(SourceLyricsFormat.qrc, "[1000,1000]甲(1000,300) (1300,100)!(1400,100)"),
                              (.krc, "[1000,1000]<0,300,0>甲<300,100,0> <400,100,0>!"),
                              (.lrc, "[00:01]Original text !")] {
            let original = try SourceLyricsParser.parseUnnormalized(string: raw, format: format)
            let optimized = try SourceLyricsParser.parseUnnormalized(string: raw, format: format, standardizeYrc: true)
            XCTAssertEqual(optimized, original)
        }
    }
}

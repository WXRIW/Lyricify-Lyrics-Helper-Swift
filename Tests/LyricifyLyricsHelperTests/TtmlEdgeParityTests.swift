import Foundation
import XCTest
@testable import LyricifyLyricsHelper

final class TtmlEdgeParityTests: XCTestCase {
    func testEdgeDocumentsAgainstUnmodifiedCSharp() throws {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("TTMLReference")
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("expected.json"))) as! [String: Any]
        for fixture in root["cases"] as! [[String: Any]] {
            let id = fixture["id"] as! String
            let input = try String(contentsOf: folder.appendingPathComponent(fixture["input"] as! String), encoding: .utf8)
            let observations = fixture["observations"] as! [String: Any]
            var diagnostics: [String] = []
            var prepared = TtmlParser.parse(input)
            if var lines = prepared.lines { AppleMusic.prepareLyrics(&lines); prepared.lines = lines }
            let outputs: [(String, LyricsData)] = [
                ("ttmlWithDiagnostics", TtmlParser.parse(input, diagnostic: { diagnostics.append($0) })),
                ("ttmlNoPronunciation", TtmlParser.parse(input, parsePronunciations: false)),
                ("ttmlOriginalChinese", TtmlParser.parse(input, useEmbeddedSimplifiedChineseLyrics: false)),
                ("applePrepared", prepared)
            ]
            for (name, actual) in outputs {
                let expected = (observations[name] as! [String: Any])["value"]!
                if let difference = ReferenceDTO.difference(ReferenceDTO.data(actual), expected, path: id + "." + name) { XCTFail(difference) }
            }
            XCTAssertEqual(diagnostics, observations["diagnostics"] as? [String], id + ".diagnostics")
        }
    }

    func testXMLLimitsAndDTDRejectionApplyToBothParserModes() {
        let dtd = "<!DOCTYPE tt [<!ENTITY external SYSTEM 'file:///nonexistent/never-read'>]><tt xmlns='http://www.w3.org/ns/ttml'><body><p begin='0s'>&external;</p></body></tt>"
        let tooLarge = "<tt xmlns='http://www.w3.org/ns/ttml'>" + String(repeating: " ", count: 4 * 1024 * 1024) + "</tt>"
        // Root is depth zero. A text node at depth 128 is accepted; depth 129 is rejected.
        func nested(depth: Int) -> String {
            "<tt xmlns='http://www.w3.org/ns/ttml'>" + String(repeating: "<div>", count: depth - 2) + "<p begin='0s'>x</p>" + String(repeating: "</div>", count: depth - 2) + "</tt>"
        }
        for parsePronunciations in [true, false] {
            for rejected in [dtd, tooLarge, nested(depth: 129)] {
                XCTAssertEqual(TtmlParser.parse(rejected, parsePronunciations: parsePronunciations).lines, [])
            }
            let literalDeclaration = "<tt xmlns='http://www.w3.org/ns/ttml'><p begin='0s'><![CDATA[<!DOCTYPE is literal text]]></p></tt>"
            XCTAssertEqual(TtmlParser.parse(literalDeclaration, parsePronunciations: parsePronunciations).lines?.map(\.text), ["<!DOCTYPE is literal text"])
            XCTAssertEqual(TtmlParser.parse(nested(depth: 128), parsePronunciations: parsePronunciations).lines?.map(\.text), ["x"])
        }
    }
    func testSubtitleBackgroundRequiresAnOriginalSubline() throws {
        for subtitle in ["Main (Backing)", "Main（Backing）", "(Backing)", "（Backing）"] {
            for hasBackground in [false, true] {
                let background = hasBackground ? "<span ttm:role='x-bg'><span begin='1s' end='2s'>(Backing)</span></span>" : ""
                let xml = """
                <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:i="http://music.apple.com/lyric-ttml-internal"><head><metadata><i:translations><i:translation type="subtitle" xml:lang="en"><i:text for="L">\(subtitle)</i:text></i:translation></i:translations></metadata></head><body><p i:key="L"><span begin="1s" end="2s">Lead</span>\(background)</p></body></tt>
                """
                for pronunciations in [false, true] {
                    let line = try XCTUnwrap(TtmlParser.parse(xml, parsePronunciations: pronunciations).lines?.first)
                    XCTAssertEqual(line.translations["en"], subtitle.hasPrefix("Main") ? "Main" : nil)
                    XCTAssertEqual(line.subLine?.translations["en"], hasBackground ? "Backing" : nil)
                }
            }
        }
    }

}

import XCTest
@testable import LyricifyLyricsHelper

final class QrcXMLUtilsTests: XCTestCase {
    func testRepairedQuotedLyricsRetainOriginalSyllableTiming() throws {
        // XmlUtils.QuotRegex/ReplaceQuot is present in the original C# Helper.
        let body = "[1000,1000]甲\"(1000,500)乙\"(1500,500)\n[3000,1000]后续(3000,1000)"
        let root = try QrcXMLUtils.create("<QrcInfos><Lyric_1 LyricContent=\"\(body)\" /></QrcInfos>")
        let text = try XCTUnwrap(root.descendants.first { $0.name == "Lyric_1" }?.attributes["LyricContent"])
        XCTAssertEqual(text, body)
        let data = try QrcParser.parse(text)
        let first = try XCTUnwrap(data.lines?.first)
        XCTAssertEqual(first.text, "甲\"乙\"")
        XCTAssertEqual(first.syllables.map(\.startTime), [1000, 1500])
        XCTAssertEqual(first.syllables.map(\.endTime), [1500, 2000])
    }
    func testEntityDeclarationsRemainAnExplicitSafetyDifference() {
        let xml = "<!DOCTYPE QrcInfos [<!ENTITY injected \"text\">]><QrcInfos><Lyric_1 LyricContent=\"[1000,1000]A(1000,1000)\" /></QrcInfos>"
        XCTAssertThrowsError(try QrcXMLUtils.create(xml))
    }
}

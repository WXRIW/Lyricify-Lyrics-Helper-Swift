import Foundation
import XCTest
@testable import LyricifyLyricsHelper

final class SourceNumericBoundaryTests: XCTestCase {
    func testSpotifyInvalidSyllableLengthsThrowBeforeConversionOrOffsetAddition() throws {
        let invalidLengths: [Any] = ["NaN", "Infinity", "-Infinity", "1e100", 1e40, -1, 1.5]
        for length in invalidLengths {
            let value: [String: Any] = ["lyrics": ["syncType": "SYLLABLE_SYNCED", "lines": [
                ["words": "A", "startTimeMs": "1000", "endTimeMs": "2000", "syllables": [
                    ["numChars": length, "startTimeMs": "1000", "endTimeMs": "2000"]
                ]]
            ]]]
            let raw = String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self)
            XCTAssertThrowsError(try SourceLyricsParser.parse(string: raw, format: .spotify), String(describing: length)) { error in
                guard case LyricsDecodingError.invalidFormat = error else { return XCTFail("Unexpected error: \(error)") }
            }
        }
    }
    func testUnrepresentableLYSPropertiesThrowInsteadOfTrapping() {
        XCTAssertThrowsError(try SourceLyricsParser.parse(string: "[999999999999999999999999999999]A(1000,100)", format: .lys))
    }
    func testLRCGapArithmeticKeepsCanonicalInt32WrappingAndHandlesWiderExtremes() {
        for next in [Int(Int32.min), Int.min] {
            let data = LyricsData(lines: [
                .line(.init(text: "First", startTime: 0, endTime: 100)),
                .line(.init(text: "Second", startTime: next))
            ])
            let result = LrcGenerator.generate(data)
            XCTAssertTrue(result.contains("[00:00.100]\n"), "Missing wrapped positive gap for \(next)")
        }
    }
}

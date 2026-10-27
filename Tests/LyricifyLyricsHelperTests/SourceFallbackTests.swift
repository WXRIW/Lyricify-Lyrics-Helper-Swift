import Foundation
import XCTest
@testable import LyricifyLyricsHelper

final class SourceFallbackTests: XCTestCase {
    private func encoded(_ value: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self)
    }
    private func part(_ text: String) -> [String: String] { ["lyric": text] }

    func testDamagedOrInvisibleNeteasePreferredLyricsUseReadableLRC() throws {
        for preferred in ["broken YRC", " \u{feff} ", "[1000,100](1000,100,0) "] {
            let raw = try encoded(["yrc": part(preferred), "lrc": part("[00:01]Fallback"),
                                   "tlyric": part("[00:01]译文")])
            for standardize in [false, true] {
                let document = try SourceLyricsParser.parseUnnormalized(string: raw, standardizeYrc: standardize)
                XCTAssertEqual(document.lines.first?.text, "Fallback", preferred)
                XCTAssertEqual(document.lines.first?.translation, "译文", preferred)
            }
        }
    }
    func testNeteaseDamagedModernSidecarsUseReadableLegacyFields() throws {
        let raw = try encoded(["yrc": part("[1000,100](1000,100,0)字"),
            "ytlrc": part(" \n "), "tlyric": part("[00:01]Translation"),
            "yromalrc": part("[00:bad]broken"), "romalrc": part("[00:01]yuán  shǐ")])
        let document = try SourceLyricsParser.parse(string: raw)
        XCTAssertEqual(document.lines.first?.text, "字")
        XCTAssertEqual(document.lines.first?.translation, "Translation")
        XCTAssertEqual(document.lines.first?.pronunciation, "yuán  shǐ")
    }
    func testNeteaseFallbackCannotHideAnInputLimitFailure() {
        XCTAssertThrowsError(try SourceLyricsParser.parseJSONEnvelope([
            "yrc": part(String(repeating: "x", count: 8 * 1024 * 1024 + 1)),
            "lrc": part("[00:01]Fallback")
        ])) { error in
            guard case LyricsDecodingError.tooLarge = error else { return XCTFail("Unexpected error: \(error)") }
        }
    }
    private func macro(rich: String, subtitles: [String] = [], plain: [String: Any]? = nil) throws -> String {
        var calls: [String: Any] = [
            "track.richsync.get": ["message": ["header": ["status_code": 200],
                "body": ["richsync": ["richsync_body": rich]]]],
            "track.subtitles.get": ["message": ["header": ["status_code": 200],
                "body": ["subtitle_list": subtitles.map { ["subtitle": ["subtitle_body": $0]] }]]]
        ]
        if let plain { calls["track.lyrics.get"] = ["message": ["header": ["status_code": 200], "body": ["lyrics": plain]]] }
        return try encoded(["message": ["body": ["macro_calls": calls]]])
    }
    func testDamagedOrEmptyMusixmatchRichsyncUsesReadableSubtitles() throws {
        for rich in ["{bad", "[]", " ", #"[{"ts":1,"te":2,"l":[]}]"#] {
            let raw = try macro(rich: rich, subtitles: ["[00:01]Subtitle"])
            let document = try SourceLyricsParser.parse(string: raw, format: .musixmatch)
            XCTAssertEqual(document.lines.first?.text, "Subtitle", rich)
            XCTAssertEqual(document.lines.first?.start, 1, rich)
            XCTAssertTrue(document.lines.first?.words.isEmpty == true, rich)
        }
    }
    func testEmptyFirstMusixmatchSubtitleDoesNotHideLaterReadableSubtitle() throws {
        let raw = try macro(rich: "[]", subtitles: ["[]", "[00:01]Readable"])
        XCTAssertEqual(try SourceLyricsParser.parse(string: raw, format: .musixmatch).lines.first?.text, "Readable")
    }
    func testDamagedMusixmatchTimedRepresentationsUsePlainOrInstrumentalResult() throws {
        let raw = try macro(rich: "broken", subtitles: ["broken subtitle"], plain: ["lyrics_body": "Plain lyrics"])
        let document = try SourceLyricsParser.parse(string: raw, format: .musixmatch)
        XCTAssertEqual(document.lines.first?.text, "Plain lyrics")
        XCTAssertFalse(document.isSynced)
        let instrumental = try macro(rich: "[]", subtitles: ["[]"], plain: ["instrumental": 1])
        XCTAssertTrue(try SourceLyricsParser.parse(string: instrumental, format: .musixmatch).isInstrumental)
    }
    func testDamagedOptionalSidecarsDoNotDiscardPrimaryLyrics() throws {
        let primary = try SourceLyricsParser.parse(string: "[00:01]Primary", format: .lrc)
        for damaged in ["<tt>", #"{"lrc":broken}"#, #"{"message":broken}"#, #"{"lyrics":broken}"#, #"{"klyric":broken}"#] {
            let result = try SourceLyricsParser.mergingAuxiliary(primary,
                translation: damaged, pronunciation: "[00:01]yuán  shǐ")
            XCTAssertEqual(result.lines.first?.text, "Primary")
            XCTAssertNil(result.lines.first?.translation)
            XCTAssertEqual(result.lines.first?.pronunciation, "yuán  shǐ")
        }
    }
    func testOptionalSidecarsCannotHideAnInputLimitFailure() throws {
        let primary = try SourceLyricsParser.parse(string: "[00:01]Primary", format: .lrc)
        XCTAssertThrowsError(try SourceLyricsParser.mergingAuxiliary(primary,
            translation: String(repeating: "x", count: 8 * 1024 * 1024 + 1))) { error in
            guard case LyricsDecodingError.tooLarge = error else { return XCTFail("Unexpected error: \(error)") }
        }
    }

    func testKnownMalformedJSONEnvelopesAreRejectedWhileLiteralBracesStayText() throws {
        for raw in [#"{"message":broken}"#, #"{"lyrics":broken}"#, #"{"klyric":broken}"#] {
            XCTAssertEqual(SourceLyricsParser.detect(raw), .auto)
            XCTAssertThrowsError(try SourceLyricsParser.parse(string: raw)) { error in
                guard case LyricsDecodingError.invalidFormat = error else { return XCTFail("Unexpected error: \(error)") }
            }
        }
        for raw in ["{Ordinary literal text}", #"{A literal "lyrics" word without a JSON key}"#] {
            XCTAssertEqual(SourceLyricsParser.detect(raw), .plainText)
            XCTAssertEqual(try SourceLyricsParser.parse(string: raw).lines.first?.text, raw)
        }
    }

}

import Foundation
import XCTest
@testable import LyricifyLyricsHelper

final class SourcePreservationTests: XCTestCase {
    func testOffsetDomainsAndLateDeclarationsRemainSeparate() throws {
        let text = "[offset:500]\r\n[00:01.000]One\r\n[offset:-200]\r\n[00:02.000]Two"
        let parsed = try ParseHelper.parseDetailed(text)
        XCTAssertEqual(parsed.lyrics?.lines?.first?.startTime, 500)
        XCTAssertEqual(parsed.source.lines.map(\.start), [1, 2])
        XCTAssertEqual(parsed.source.sourceOffset, 0.2)
        XCTAssertEqual(parsed.sourceInfo.offsetDeclarations.map(\.row), [0, 2])
        XCTAssertEqual(parsed.sourceInfo.offsetDeclarations.map(\.milliseconds), [500, -200])
        XCTAssertEqual(parsed.sourceInfo.sourceOffsetConsumption, .notConsumed)
        XCTAssertEqual(parsed.sourceInfo.canonicalOffsetConsumption, .consumedByCanonicalParser)
        XCTAssertEqual(parsed.sourceInfo.originalText, text)
    }
    func testLRCPlaybackTimingMatchesCanonicalWithoutChangingSourceProjection() throws {
        let fixtures = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let paths = ["Reference/Inputs/lrc-offset-late.txt", "Reference/Inputs/lrc-offset-positive.txt",
                     "Reference/Inputs/lrc-offset-negative.txt", "TextEdges/Inputs/lrc-offset-inline.txt",
                     "TextEdges/Inputs/lrc-offset-letters.txt", "TextEdges/Inputs/lrc-attribute-adjacent.txt",
                     "TextEdges/Inputs/lrc-fraction-long.txt"]
        for path in paths {
            let text = try String(contentsOf: fixtures.appendingPathComponent(path), encoding: .utf8)
            let source = try SourceLyricsParser.parseUnnormalized(string: text, format: .lrc)
            let compatible = try LrcParser.parse(text)
            let projected = try SourceLyricsParser.parseUnnormalized(string: text, format: .lrc, lrcPlaybackTiming: true)
            let actual = projected.lines.map { ($0.text, Int((($0.start + projected.sourceOffset) * 1000).rounded())) }
                .sorted { $0.1 < $1.1 }
            let expected = try XCTUnwrap(compatible.lines).map { ($0.text, $0.startTime ?? 0) }
            XCTAssertEqual(actual.map(\.0), expected.map(\.0), path)
            XCTAssertEqual(actual.map(\.1), expected.map(\.1), path)
            XCTAssertEqual(try ParseHelper.parseSource(text, format: .lrc), source, path)
        }
    }
    func testDetailedTTMLPreservesAllTracksAndIndependentTiming() throws {
        let text = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:i="http://music.apple.com/lyric-ttml-internal" xml:lang="ja">
          <head><metadata><i:transliterations>
            <i:transliteration xml:lang="ja-Latn"><i:text for="line-a"><span begin="1.1s" end="1.7s">ka  </span><span begin="1.8s" end="2.4s">na</span></i:text></i:transliteration>
            <i:transliteration xml:lang="zh-Latn-pinyin"><i:text for="line-a"></i:text></i:transliteration>
            <i:transliteration><i:text for="unknown" begin="0s"> unmapped </i:text></i:transliteration>
          </i:transliterations></metadata></head>
          <body><div><p i:key="line-a" begin="1s" end="2s"><span begin="1s" end="1.5s">か</span><span begin="1.5s" end="2s">な</span></p></div></body>
        </tt>
        """
        let parsed = try ParseHelper.parseDetailed(text)
        XCTAssertTrue(parsed.sourceInfo.hasNativePronunciationDeclaration)
        XCTAssertEqual(parsed.sourceInfo.nativePronunciationLanguages, ["ja-Latn", "zh-Latn-pinyin"])
        let tracks = try XCTUnwrap(parsed.sourceInfo.xml).descendants.filter { $0.name == "transliteration" }
        XCTAssertEqual(tracks.count, 3)
        XCTAssertEqual(tracks[1].children.first?.text, "")
        XCTAssertNil(tracks[2].attributes["xml:lang"])
        XCTAssertEqual(tracks[2].children.first?.attributes["for"], "unknown")
        XCTAssertEqual(tracks[0].descendants.first(where: { $0.name == "span" })?.attributes["begin"], "1.1s")
        XCTAssertEqual(parsed.source.lines[0].pronunciationWords.first?.start, 1.1)
        XCTAssertEqual(parsed.source.lines[0].pronunciationWords.first?.range.location, 0)
        XCTAssertEqual(parsed.source.lines[0].words.first?.start, 1)
        XCTAssertEqual(parsed.sourceInfo.originalText, text)
        XCTAssertEqual(try ParseHelper.parseDetailed(text), parsed)
        XCTAssertEqual(try JSONDecoder().decode(LyricsParseResult.self, from: JSONEncoder().encode(parsed)), parsed)
    }
    func testSourceTTMLAssociatesExactUnicodeKeysOnly() throws {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
            .appendingPathComponent("TTMLReference/Inputs")
        func parse(_ name: String) throws -> LyricsParseResult {
            let text = try String(contentsOf: folder.appendingPathComponent(name + ".ttml"), encoding: .utf8)
            return try ParseHelper.parseDetailed(text)
        }
        let unknown = try parse("unicode-distinct-keys")
        XCTAssertNil(unknown.source.lines.first?.pronunciation)
        XCTAssertTrue(unknown.sourceInfo.hasNativePronunciationDeclaration)
        let distinct = try parse("unicode-distinct-paragraphs")
        XCTAssertEqual(distinct.source.lines.map(\.pronunciation), ["first", "second"])
    }
    func testAmbiguousNativePronunciationsAreNotAssigned() throws {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
            .appendingPathComponent("TTMLReference/Inputs")
        func parse(_ name: String) throws -> LyricsParseResult {
            try ParseHelper.parseDetailed(String(contentsOf: folder.appendingPathComponent(name + ".ttml"), encoding: .utf8))
        }
        let repeatedKey = try parse("duplicate-pronunciation-line-key")
        XCTAssertEqual(repeatedKey.source.lines.map(\.pronunciation), [nil, nil])
        XCTAssertTrue(repeatedKey.sourceInfo.hasNativePronunciationDeclaration)
        XCTAssertTrue(repeatedKey.diagnostics.contains { $0.code == .ambiguousLineKey })
        let repeatedLanguage = try parse("duplicate-language-case")
        // The unique Japanese entry is not a reading of this Chinese line.
        XCTAssertNil(repeatedLanguage.source.lines.first?.pronunciation)
        XCTAssertTrue(repeatedLanguage.sourceInfo.hasNativePronunciationDeclaration)
        XCTAssertTrue(repeatedLanguage.diagnostics.contains { $0.code == .duplicatePronunciationEntry })
    }
    func testSourcePronunciationLanguageInheritsFromText() throws {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
            .appendingPathComponent("TTMLReference/Inputs")
        let input = try String(contentsOf: folder.appendingPathComponent("pronunciation-text-language.ttml"), encoding: .utf8)
        let parsed = try ParseHelper.parseDetailed(input)
        XCTAssertEqual(parsed.lyrics?.lines?.first?.pronunciation, "zi")
        XCTAssertEqual(parsed.source.lines.first?.pronunciation, "zi")
        XCTAssertEqual(parsed.source.lines.first?.pronunciationWords.first?.start, 1.1)
        XCTAssertEqual(parsed.source.lines.first?.pronunciationWords.first?.end, 1.9)
        XCTAssertEqual(parsed.source.nativePronunciationLanguages, ["ja-Latn", "zh-Latn"])
    }
    func testPronunciationBackgroundsUseIdentityInsteadOfTrackOrder() throws {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
            .appendingPathComponent("TTMLReference/Inputs")
        func parse(_ name: String) throws -> SourceDocument {
            try ParseHelper.parseSource(String(contentsOf: folder.appendingPathComponent(name + ".ttml"), encoding: .utf8))
        }
        let reversed = try parse("background-identities")
        XCTAssertEqual(reversed.lines.first?.backgroundVocals.map(\.pronunciation), ["bing", "ding"])
        let ordinal = try parse("background-ordinal")
        XCTAssertEqual(ordinal.lines.first?.backgroundVocals.map(\.pronunciation), ["bing", "ding"])
        let input = try String(contentsOf: folder.appendingPathComponent("background-identities.ttml"), encoding: .utf8)
        let upper = try ParseHelper.parseSource(input.replacingOccurrences(of: "x-bg", with: "X-BG"))
        XCTAssertEqual(upper.lines.first?.backgroundVocals.map(\.pronunciation), ["bing", "ding"])
        let ambiguous = try parse("background-ambiguous-fallback")
        XCTAssertEqual(ambiguous.lines.first?.backgroundVocals.map(\.pronunciation), [nil, nil])
        XCTAssertTrue(ambiguous.hasNativePronunciation)
    }
    func testTextLanguageIgnoresOtherNamespaces() throws {
        let input = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:it="http://music.apple.com/lyric-ttml-internal" xml:lang="zh"><head><metadata><it:transliterations><it:transliteration xml:lang="zh-Latn"><it:text for="L" it:lang="ja-Latn">zi</it:text></it:transliteration></it:transliterations></metadata></head><body><div><p it:key="L" begin="1s" end="2s">字</p></div></body></tt>
        """
        let parsed = try ParseHelper.parseDetailed(input)
        XCTAssertEqual(parsed.source.lines.first?.pronunciation, "zi")
        XCTAssertEqual(parsed.lyrics?.lines?.first?.pronunciation, "zi")
    }
    func testNativePronunciationPreservesWhitespaceBreaksAndIndependentTimes() throws {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
            .appendingPathComponent("TTMLReference/Inputs")
        let input = try String(contentsOf: folder.appendingPathComponent("pronunciation-whitespace-comments.ttml"), encoding: .utf8)
        let parsed = try ParseHelper.parseDetailed(input)
        let line = try XCTUnwrap(parsed.source.lines.first)
        XCTAssertEqual(line.pronunciation, " \njiǎ\na \t ")
        XCTAssertEqual(line.pronunciation, parsed.lyrics?.lines?.first?.pronunciation)
        XCTAssertEqual(line.pronunciationWords.map(\.text), ["jiǎ\na"])
        XCTAssertEqual(line.pronunciationWords.first?.start, 0)
        XCTAssertEqual(line.pronunciationWords.first?.end, 1)
        XCTAssertEqual(line.pronunciationWords.first?.range.location, 2)
        let words = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:it="http://music.apple.com/lyric-ttml-internal" xml:lang="zh"><head><metadata><it:transliterations><it:transliteration xml:lang="zh-Latn"><it:text for="L"><span begin="1.1s" end="1.5s"> a </span><span begin="1.5s" end="1.9s"> b </span><span begin="2s"> untimed</span></it:text></it:transliteration></it:transliterations></metadata></head><body><div><p it:key="L" begin="1s" end="3s">字</p></div></body></tt>
        """
        let independent = try XCTUnwrap(ParseHelper.parseSource(words).lines.first)
        XCTAssertEqual(independent.pronunciation, " a  b  untimed")
        XCTAssertEqual(independent.pronunciationWords.map(\.text), [" a ", " b "])
        XCTAssertEqual(independent.pronunciationWords.map(\.start), [1.1, 1.5])
        XCTAssertEqual(independent.pronunciationWords.map(\.end), [1.5, 1.9])
    }
    func testSourceTTMLAgentIdentifiersUseExactUTF16Identity() throws {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
            .appendingPathComponent("TTMLReference/Inputs")
        let input = try String(contentsOf: folder.appendingPathComponent("agent-distinct-unicode-id.ttml"), encoding: .utf8)
        let document = try ParseHelper.parseSource(input)
        XCTAssertEqual(document.lines.map(\.alignment), [.leading, .trailing])
        XCTAssertEqual(document.vocalistCount, 2)
    }
    func testEmptyNativeDeclarationDoesNotBecomeAbsent() throws {
        let text = "<tt xmlns='http://www.w3.org/ns/ttml' xmlns:i='http://music.apple.com/lyric-ttml-internal'><head><metadata><i:transliterations/></metadata></head><body><div><p begin='1s' end='2s'>Text</p></div></body></tt>"
        let parsed = try ParseHelper.parseDetailed(text)
        XCTAssertTrue(parsed.sourceInfo.hasNativePronunciationDeclaration)
        XCTAssertEqual(parsed.source.nativePronunciationLanguages, [])
        XCTAssertEqual(parsed.sourceInfo.nativePronunciationLanguages, [])
        XCTAssertEqual(parsed.source.lines.first?.pronunciation, nil)
    }
    func testUTF16RangesRetainEmojiCombiningCharactersAndSpaces() throws {
        let document = try ParseHelper.parseSource("[4]😀 (1000,200)é(1200,300)", format: .lys)
        let line = try XCTUnwrap(document.lines.first)
        XCTAssertEqual(line.text, "😀 é")
        XCTAssertEqual(line.words.map(\.range.length), [3, 2])
        XCTAssertEqual(line.words.map(\.range.location), [0, 3])
        XCTAssertEqual(line.words[1].syllables[0].text, "é")
    }
    func testXMLDepthAndInputLimitsRejectBeforeProjection() {
        let nested = "<tt>" + String(repeating: "<span>", count: 130) + String(repeating: "</span>", count: 130) + "</tt>"
        XCTAssertThrowsError(try LyricsXMLTree.parse(nested))
        XCTAssertThrowsError(try ParseHelper.parseSource(String(repeating: "a", count: 8 * 1024 * 1024 + 1)))
    }
}

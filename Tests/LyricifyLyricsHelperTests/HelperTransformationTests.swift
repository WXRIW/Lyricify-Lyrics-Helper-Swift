import Foundation
import XCTest
@testable import LyricifyLyricsHelper

final class HelperTransformationTests: XCTestCase {
    private func fixture() throws -> [String: Any] {
        let root = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        return try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("Helpers/expected.json"))) as! [String: Any]
    }
    private func equal(_ actual: Any, _ expected: Any, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        if let difference = ReferenceDTO.difference(actual, expected, path: name) { XCTFail(difference, file: file, line: line) }
    }
    func testGeneralAndExplicitTransformationsAgainstCSharp() throws {
        let data = try fixture()
        for value in data["strings"] as! [[String: Any]] {
            let text = value["input"] as! String
            let actual: [String: Any] = [
                "input": text, "duoSpaces": StringHelper.removeDuoSpaces(text), "tripleSpaces": StringHelper.removeTripleSpaces(text),
                "comma": StringHelper.fixCommaAfterSpace(text), "duoNewlines": StringHelper.removeDuoBackslashN(text), "carriageReturns": StringHelper.removeBackslashR(text),
                "controls": StringHelper.removeControlChars(text, excluding: ["\n"]), "fixIWords": StringHelper.fixIWords(text), "upperFirst": StringHelper.toUpperFirst(text),
                "brackets": text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? NSNull() : StringHelper.removeFrontBackBrackets(text),
                "hasCJK": StringHelper.hasCJK(text), "hasCJKColon": StringHelper.hasCJK(text, includeColon: true), "isCJK": StringHelper.isCJK(text), "isCJKColon": StringHelper.isCJK(text, includeColon: true),
                "optimizeCJK": StringHelper.optimizeCJK(text), "number": StringHelper.isNumber(text), "emoji": StringHelper.containsEmoji(text),
                "toSC": ChineseHelper.toSC(text), "toTC": ChineseHelper.toTC(text), "canStartNewLine": StringHelper.canStartNewLine(text)
            ]
            equal(actual, value, "StringHelper[\(text.debugDescription)]")
        }
        for value in try XCTUnwrap(data["comparisons"] as? [[String: Any]]) {
            let lhs = value["left"] as? String, rhs = value["right"] as? String
            equal(StringHelper.isSame(lhs, rhs), value["same"]!, "StringHelper.isSame")
            equal(StringHelper.isSameWhiteSpace(lhs, rhs), value["whiteSpace"]!, "StringHelper.isSameWhiteSpace")
            equal(StringHelper.isSameTrim(lhs, rhs), value["trim"]!, "StringHelper.isSameTrim")
        }
        for value in data["times"] as! [[String: Any]] {
            equal(ReferenceDTO.null(StringHelper.getMillisecondsFromString(value["input"] as! String)), value["value"]!, "timestamp.\(value["input"]!)")
        }
        for value in data["explicit"] as! [[String: Any]] {
            let text = value["input"] as! String
            equal(["input": text, "clean": Explicit.clean(text), "strong": Explicit.clean(text, strong: true), "restored": Explicit.fixExplicit(text)], value, "Explicit[\(text)]")
        }
        for value in data["instrumental"] as! [[String: Any]] { equal(InstrumentalHelper.isInstrumental(value["input"] as? String), value["value"]!, "Instrumental[\(value["input"]!)]") }
    }
    func testOptimizationTransformationsAgainstCSharp() throws {
        let data = try fixture()
        for value in data["info"] as! [[String: Any]] {
            let lines = (value["input"] as! [String]).map { Line.line(LineInfo(text: $0)) }
            let metadata = TrackMetadata(title: "Song", artist: "Artist")
            equal(InfoLines.checkInfoLines(lines, trackInfo: metadata), value["flags"]!, "info.flags")
            equal(InfoLines.getHeadingInfoLinesCount(lines, trackInfo: metadata), value["heading"]!, "info.heading")
            equal(InfoLines.getEndingInfoLinesCount(lines, trackInfo: metadata), value["ending"]!, "info.ending")
        }
        for value in data["optimizations"] as! [[String: Any]] {
            var line = Line.syllable(SyllableLineInfo(syllables: (value["input"] as! [String]).enumerated().map { .syllable(.init(text: $0.element, startTime: $0.offset * 100, endTime: $0.offset * 100 + 100)) }))
            switch value["operation"] as! String {
            case "yrc": Yrc.standardizeYrcLyrics(&line)
            case "musixmatch": Musixmatch.standardizeMusixmatchLyrics(&line)
            default: AppleMusic.prepareLyrics(&line)
            }
            equal(ReferenceDTO.line(line), value["value"]!, "optimize.\(value["operation"]!)")
        }
        for value in data["capitalization"] as! [[String: Any]] {
            var lines = (value["input"] as! [String]).map { Line.line(LineInfo(text: $0)) }
            AppleMusic.capitalizationNormalization(&lines)
            equal(lines.map(\.text), value["output"]!, "capitalization")
        }
    }
    func testModelContractsOverrideResetAndOffsetAgainstCSharp() throws {
        let expected = try fixture()["modelContracts"] as! [String: Any]
        let a = SyllableInfo(text: "甲", startTime: 0, endTime: 500, pronunciations: ["zh-Latn-pinyin": ["jiǎ"], "ja-Latn": ["kou"]])
        let b = SyllableInfo(text: "乙", startTime: 500, endTime: 900, pronunciations: ["zh-Latn-pinyin": ["yǐ"]])
        let group = FullSyllableInfo(subItems: [a, b], groupPronunciations: ["ja-Latn": ["kou otsu"]])
        var line = Line.fullSyllable(FullSyllableLineInfo(syllables: [.full(group)], subLine: .fullLine(FullLineInfo(text: "背景", startTime: 0)), translations: ["zh": "合成测试", "en": "Synthetic test"]))
        equal(ReferenceDTO.line(line), expected["initial"]!, "model.initial")
        line.pronunciation = "override"
        equal(ReferenceDTO.line(line), expected["explicitOverride"]!, "model.override")
        line.pronunciation = nil
        equal(ReferenceDTO.line(line), expected["nilReset"]!, "model.reset")
        OffsetHelper.addOffset(&line, offset: 500)
        equal(ReferenceDTO.line(line), expected["offsetPlus500"]!, "model.offset")
        equal([ReferenceDTO.line(.line(.init(text: "unknown"))), ReferenceDTO.line(.line(.init(text: "zero", startTime: 0, endTime: 0)))], expected["nilVersusZero"]!, "model.nilVersusZero")
    }
    func testTimeBoundariesAndGeneratorsAgainstCSharp() throws {
        let data = try fixture()
        for value in try XCTUnwrap(data["timeBoundaries"] as? [[String: Any]]) {
            let start = value["start"] as! Int, end = value["end"] as! Int
            let first = SyllableInfo(text: "a", startTime: start, endTime: end)
            let second = SyllableInfo(text: "b", startTime: end, endTime: start)
            let group = FullSyllableInfo(subItems: [first])
            let line = Line.syllable(.init(syllables: [.syllable(first), .syllable(second)]))
            let plain = Line.line(.init(text: "main", startTime: start, endTime: end, subLine: .line(.init(text: "sub", startTime: 0, endTime: 100))))
            var offset = LineInfo(text: "offset", startTime: start, endTime: end)
            OffsetHelper.addOffset(&offset, offset: 100)
            equal(ReferenceDTO.syllable(.syllable(first)), value["syllable"]!, "boundary.syllable")
            equal(ReferenceDTO.syllable(.full(group)), value["group"]!, "boundary.group")
            equal(ReferenceDTO.line(line), value["syllableLine"]!, "boundary.syllableLine")
            equal(ReferenceDTO.line(plain), value["plain"]!, "boundary.plain")
            equal(ReferenceDTO.line(.line(offset)), value["offsetPlus100"]!, "boundary.offset")
            let lyrics = LyricsData(lines: [line])
            equal(LyricifySyllableGenerator.generate(lyrics), value["lys"]!, "boundary.lys")
            equal(QrcGenerator.generate(lyrics), value["qrc"]!, "boundary.qrc")
            equal(KrcGenerator.generate(lyrics), value["krc"]!, "boundary.krc")
            equal(YrcGenerator.generate(lyrics), value["yrc"]!, "boundary.yrc")
        }
        let wider = 1 << 33
        XCTAssertEqual(SyllableInfo(startTime: wider, endTime: wider + 100).duration, 100)
        XCTAssertEqual(SyllableInfo(startTime: Int.max, endTime: Int.min).duration, 1)
        XCTAssertEqual(LineInfo(startTime: Int.min, endTime: Int.max).duration, -1)
        var wideLine = LineInfo(startTime: Int.min, endTime: Int.max)
        OffsetHelper.addOffset(&wideLine, offset: 1)
        XCTAssertEqual(wideLine.startTime, Int.max)
        XCTAssertEqual(wideLine.endTime, Int.max - 1)
    }
    func testNumberMatchesUpstreamRegexUTF16AndFinalLF() {
        XCTAssertTrue(StringHelper.isNumber("123\n"))
        XCTAssertTrue(StringHelper.isNumber("١٢٣"))
        XCTAssertFalse(StringHelper.isNumber("𝟘"))
        XCTAssertFalse(StringHelper.isNumber("123\r\n"))
        XCTAssertFalse(StringHelper.isNumber("\n"))
    }
    func testLRCFormattingUsesUpstreamFloatPrecision() {
        XCTAssertEqual(StringHelper.formatTimeMsToTimestampString(16_777_217), "279:37.216")
        let data = LyricsData(lines: [.line(.init(text: "Long recording", startTime: 16_777_217))])
        XCTAssertEqual(LrcGenerator.generate(data), "[279:37.216]Long recording\n")
    }
    func testMalformedTimeAndEmptyCollectionsDoNotTrap() {
        XCTAssertNil(StringHelper.getMillisecondsFromString("-9223372036854775808:00"))
        XCTAssertNil(StringHelper.getMillisecondsFromString("1:9223372036854775807.9"))
        XCTAssertEqual(StringHelper.removeFrontBackBrackets(""), "")
        var line = Line.syllable(.init())
        Yrc.standardizeYrcLyrics(&line)
        AppleMusic.prepareLyrics(&line)
        XCTAssertTrue(line.syllables.isEmpty)
        XCTAssertNil(line.startTime)
        XCTAssertNil(line.endTime)
    }
    func testValueCopiesAndDowngradeRetainNativePronunciation() {
        let original = SyllableInfo(text: "甲", startTime: 0, endTime: 500, pronunciations: ["zh-Latn": ["jiǎ"]])
        var copy = PronunciationHelper.clone(original, text: "copy")
        copy.pronunciations["zh-Latn"] = ["changed"]
        XCTAssertEqual(original.pronunciations["zh-Latn"], ["jiǎ"])
        let child = SyllableInfo(text: "乙", startTime: 500, endTime: 900, pronunciations: ["zh-Latn": ["yǐ"]])
        let source = Line.fullSyllable(FullSyllableLineInfo(syllables: [.full(.init(subItems: [original, child], groupPronunciations: ["ja-Latn": ["kou otsu"]]))], translations: ["en": "Synthetic"], pronunciation: "manual", unassignedPronunciations: ["zh-Latn": ["whole"]]))
        let plain = SyncDowngrade.downgradeToLineSynced(source)
        XCTAssertEqual(plain.text, "甲乙")
        XCTAssertEqual(plain.translations, source.translations)
        XCTAssertEqual(plain.pronunciations, source.pronunciations)
        XCTAssertEqual(plain.pronunciation, "manual")
        XCTAssertEqual(plain.startTime, 0)
        XCTAssertEqual(plain.endTime, 900)
        var target = Line.fullLine(.init(text: "target"))
        PronunciationHelper.copyPronunciations(from: source, to: &target)
        XCTAssertEqual(target.pronunciations, source.pronunciations)
        target.pronunciations["zh-Latn"] = ["changed"]
        XCTAssertEqual(source.pronunciations["zh-Latn"], ["whole"])
    }
}

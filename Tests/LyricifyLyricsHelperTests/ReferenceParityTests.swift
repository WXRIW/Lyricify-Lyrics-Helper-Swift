import Foundation
import XCTest
@testable import LyricifyLyricsHelper

/// Expected values are exported by the pinned C# assembly, not by Swift.
/// Comparison includes concrete line/group types, nil, metadata, all language
/// entries, untouched background timestamps and exact generated strings.
final class ReferenceParityTests: XCTestCase {
    private func fixtures() throws -> (URL, [[String: Any]]) {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("Reference")
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("expected.json"))) as! [String: Any]
        return (folder, root["cases"] as! [[String: Any]])
    }
    private func inputText(_ url: URL) throws -> String {
        let bytes = try Data(contentsOf: url)
        let encoding: String.Encoding = bytes.starts(with: [0xff, 0xfe]) || bytes.starts(with: [0xfe, 0xff]) ? .utf16 : .utf8
        return try XCTUnwrap(String(data: bytes, encoding: encoding)).trimmingCharacters(in: CharacterSet(charactersIn: "\u{feff}"))
    }
    func testParsersAndDetectionAgainstCSharp() throws {
        let (folder, cases) = try fixtures()
        for value in cases {
            let id = value["id"] as! String
            if id == "ttml-dtd" { continue } // Explicit safety divergence: entities are never expanded.
            let input = try inputText(folder.appendingPathComponent(value["input"] as! String))
            let observations = value["observations"] as! [String: Any]
            let type = try XCTUnwrap(TypeHelper.tryParseRawType(value["rawType"] as? String) ?? ((value["rawType"] as? String) == "Unknown" ? .unknown : nil))
            let detection = (observations["detected"] as! [String: Any])["value"] as! [String: Any]
            XCTAssertEqual(TypeHelper.getLyricsTypes(input).rawValue, detection["rawValue"] as? Int, id + ".detected")
            for (name, actual) in [("parseExplicit", try ParseHelper.parseLyrics(input, rawType: type)), ("parseAuto", try ParseHelper.parseLyrics(input))] {
                let expected = (observations[name] as! [String: Any])["value"]!
                assertJSON(ReferenceDTO.data(actual), expected, id + "." + name)
            }
        }
    }
    func testGeneratorsAndOffsetsAgainstCSharp() throws {
        let (folder, cases) = try fixtures()
        for value in cases {
            let id = value["id"] as! String
            if id == "ttml-dtd" { continue } // Explicit safety divergence: entities are never expanded.
            let input = try inputText(folder.appendingPathComponent(value["input"] as! String))
            let observations = value["observations"] as! [String: Any]
            let type = TypeHelper.tryParseRawType(value["rawType"] as? String) ?? .unknown
            let parsed = try ParseHelper.parseLyrics(input, rawType: type)
            for (name, observation) in observations["generate"] as! [String: [String: Any]] {
                let outputType = try XCTUnwrap(TypeHelper.tryParseRawType(name)).lyricsType
                let actual = parsed.flatMap { GenerateHelper.generateString($0, lyricsType: outputType) }
                assertJSON(actual as Any? ?? NSNull(), observation["value"]!, id + ".generate." + name)
            }
            let offset = parsed.map { OffsetHelper.offsetting($0, by: 500) }
            assertJSON(ReferenceDTO.data(offset), (observations["offsetPlus500"] as! [String: Any])["value"]!, id + ".offset")
        }
    }
    func testTTMLOptionsAndPreparationAgainstCSharp() throws {
        let (folder, cases) = try fixtures()
        for value in cases where value["rawType"] as? String == "Ttml" {
            let id = value["id"] as! String
            if id == "ttml-dtd" { continue } // Explicit safety divergence: entities are never expanded.
            let input = try inputText(folder.appendingPathComponent(value["input"] as! String))
            let observations = value["observations"] as! [String: Any]
            let options: [(String, LyricsData)] = [
                ("ttmlNoPronunciation", TtmlParser.parse(input, parsePronunciations: false)),
                ("ttmlOriginalChinese", TtmlParser.parse(input, useEmbeddedSimplifiedChineseLyrics: false))
            ]
            for (name, output) in options { assertJSON(ReferenceDTO.data(output), (observations[name] as! [String: Any])["value"]!, id + "." + name) }
        }
    }
    func testDTDIsRejectedInsteadOfExpandingEntities() {
        let xml = "<!DOCTYPE tt [<!ENTITY e 'expanded'>]><tt xmlns='http://www.w3.org/ns/ttml'><body><div><p begin='1s'>&e;</p></div></body></tt>"
        XCTAssertEqual(TtmlParser.parse(xml).lines, [])
        XCTAssertEqual(TtmlParser.parse(xml, parsePronunciations: false).lines, [])
        XCTAssertThrowsError(try SourceTTMLParser.parse(xml))
    }
    private func assertJSON(_ actual: Any, _ expected: Any, _ context: String, file: StaticString = #filePath, line: UInt = #line) {
        if let difference = ReferenceDTO.difference(actual, expected, path: context) { XCTFail(difference, file: file, line: line) }
    }
}

enum ReferenceDTO {
    static func null(_ value: Any?) -> Any { value ?? NSNull() }
    static let types = ["Unknown", "LyricifySyllable", "LyricifyLines", "Lrc", "Qrc", "Krc", "Yrc", "Ttml", "Spotify", "Musixmatch"]
    static let syncs = ["Unknown", "SyllableSynced", "LineSynced", "MixedSynced", "Unsynced"]
    static func enumValue(_ value: Int, names: [String]) -> [String: Any] { ["name": names[value], "rawValue": value] }
    static func data(_ input: LyricsData?) -> Any {
        guard let input else { return NSNull() }
        let file: Any = input.file.map { value -> [String: Any] in
            var additional: Any = NSNull()
            if let info = value.additionalInfo {
                func attributes(_ values: [LyricsAttribute]?) -> Any { null(values?.map { ["Key": $0.key, "Value": $0.value] }) }
                switch info {
                case .general(let info): additional = ["type": "GeneralAdditionalInfo", "properties": ["Attributes": attributes(info.attributes)]]
                case .krc(let info): additional = ["type": "KrcAdditionalInfo", "properties": ["Hash": null(info.hash), "Attributes": attributes(info.attributes)]]
                case .spotify(let info): additional = ["type": "SpotifyAdditionalInfo", "properties": ["Provider": null(info.provider), "ProviderLyricsId": null(info.providerLyricsId), "ProviderDisplayName": null(info.providerDisplayName), "LyricsLanguage": null(info.lyricsLanguage)]]
                }
            }
            return ["type": enumValue(value.type.rawValue, names: types), "syncType": enumValue(value.syncTypes.rawValue, names: syncs), "additionalInfo": additional]
        } as Any? ?? NSNull()
        let track: Any = input.trackMetadata.map { value -> [String: Any] in
            ["type": "TrackMetadata", "properties": ["Title": null(value.title), "Artist": null(value.artist), "Album": null(value.album), "AlbumArtist": null(value.albumArtist), "DurationMs": null(value.durationMs), "Isrc": null(value.isrc), "Language": null(value.language)]]
        } as Any? ?? NSNull()
        return ["type": "LyricsData", "file": file, "trackMetadata": track, "writers": null(input.writers), "lines": null(input.lines?.map(line))]
    }
    static func pronunciation(_ value: Pronunciations) -> [[String: Any]] { value.entries.map { ["language": $0.language, "parts": $0.values] } }
    static func syllable(_ value: Syllable) -> [String: Any] {
        var result: [String: Any] = ["text": value.text, "startTime": value.startTime, "endTime": value.endTime, "duration": value.duration, "pronunciations": pronunciation(value.pronunciations)]
        switch value {
        case .syllable: result["type"] = "SyllableInfo"; result["subItems"] = NSNull(); result["groupPronunciations"] = NSNull()
        case .full(let full): result["type"] = "FullSyllableInfo"; result["subItems"] = full.subItems.map { syllable(.syllable($0)) }; result["groupPronunciations"] = pronunciation(full.groupPronunciations)
        }
        return result
    }
    static func line(_ value: Line) -> [String: Any] {
        let type: String
        switch value { case .line: type = "LineInfo"; case .syllable: type = "SyllableLineInfo"; case .fullLine: type = "FullLineInfo"; case .fullSyllable: type = "FullSyllableLineInfo" }
        let isSyllable: Any = value.isSyllable ? !value.syllables.isEmpty : NSNull()
        var result: [String: Any] = ["type": type, "text": value.text, "startTime": null(value.startTime), "endTime": null(value.endTime), "duration": null(value.duration),
            "alignment": enumValue(value.alignment.rawValue, names: ["Unspecified", "Left", "Right"]), "fullText": value.fullText,
            "startTimeWithSubLine": null(value.startTimeWithSubLine), "endTimeWithSubLine": null(value.endTimeWithSubLine), "durationWithSubLine": null(value.durationWithSubLine),
            "subLine": null(value.subLine.map(line)), "syllables": value.isSyllable ? value.syllables.map(syllable) : NSNull(), "isSyllable": isSyllable,
            "chineseTranslation": NSNull(), "translations": NSNull(), "pronunciations": NSNull(), "pronunciation": NSNull(), "pronunciationOverride": NSNull(), "pronunciationLanguage": NSNull(), "unassignedPronunciations": NSNull()]
        if value.isFull {
            result["chineseTranslation"] = null(value.translations["zh"])
            result["translations"] = value.translations.map { ["language": $0.key, "text": $0.value] }.sorted { $0["language"]! < $1["language"]! }
            result["pronunciations"] = pronunciation(value.pronunciations)
            result["pronunciation"] = null(value.pronunciation)
            result["pronunciationOverride"] = null(value.pronunciationOverride)
            result["pronunciationLanguage"] = null(value.pronunciationLanguage)
            if case .fullSyllable(let line) = value { result["unassignedPronunciations"] = pronunciation(line.unassignedPronunciations) }
        }
        return result
    }
    static func difference(_ actual: Any, _ expected: Any, path: String) -> String? {
        if let actual = actual as? [String: Any], let expected = expected as? [String: Any] {
            if Set(actual.keys) != Set(expected.keys) { return "\(path): keys \(actual.keys.sorted()) != \(expected.keys.sorted())" }
            for key in expected.keys.sorted() { if let failure = difference(actual[key]!, expected[key]!, path: path + "." + key) { return failure } }; return nil
        }
        if var actual = actual as? [Any], var expected = expected as? [Any] {
            if actual.count != expected.count { return "\(path): array count \(actual.count) != \(expected.count)" }
            // Translation dictionaries are unordered; pronunciation arrays and
            // metadata attributes remain ordered and are compared verbatim.
            if path.hasSuffix(".translations") {
                func language(_ value: Any) -> String { (value as? [String: Any])?["language"] as? String ?? "" }
                actual.sort { language($0) < language($1) }; expected.sort { language($0) < language($1) }
            }
            for index in actual.indices { if let failure = difference(actual[index], expected[index], path: "\(path)[\(index)]") { return failure } }; return nil
        }
        return (actual as AnyObject).isEqual(expected) ? nil : "\(path): \(actual) != \(expected)"
    }
}

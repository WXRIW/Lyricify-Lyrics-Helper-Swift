import Foundation
import XCTest
@testable import LyricifyLyricsHelper

final class OffsetSnapshotTests: XCTestCase {
    func testEveryLRCDeclarationHasOriginalRangeAndActualConsumption() throws {
        let input = "😀noise[offset:100][offset:200]\r\n[00:01]first [offset:300]\r\n[00:02][offset:400]tail\r[offset:-500]\r\n[00:03]last"
        let result = try ParseHelper.parseDetailed(input, rawType: .lrc)
        let declarations = result.sourceInfo.offsetDeclarations
        XCTAssertEqual(declarations.map(\.rawValue), ["100", "200", "300", "400", "-500"])
        XCTAssertEqual(declarations.map(\.row), [0, 0, 1, 2, 3])
        XCTAssertEqual(declarations.map(\.canonicalConsumption), [.consumedByCanonicalParser, .consumedByCanonicalParser, .notConsumed, .notConsumed, .consumedByCanonicalParser])
        XCTAssertEqual(declarations.map(\.canonicalMilliseconds), [100, 200, nil, nil, -2500])
        XCTAssertEqual(declarations.map(\.milliseconds), [100, 200, 300, 400, -500])
        XCTAssertEqual(result.lyrics?.lines?.map(\.startTime), [800, 1800, 5500])
        XCTAssertEqual(result.lyrics, try LrcParser.parse(input))
        XCTAssertEqual(result.sourceInfo.canonicalOffsetConsumption, .consumedByCanonicalParser)
        for declaration in declarations {
            let range = try XCTUnwrap(declaration.range)
            XCTAssertEqual((input as NSString).substring(with: range.nsRange), "[offset:\(declaration.rawValue)]")
        }
    }
    func testMetadataConsumptionFollowsEachParserPreprocessing() throws {
        let cases: [(LyricsRawTypes, String, [LyricsSourceInfo.OffsetConsumption], [Int?])] = [
            (.qrc, " \r\n[offset:100]\n[offset:no]\n[1000,100]a(1000,100)", [.consumedByCanonicalParser, .notConsumed], [100, nil]),
            (.lyricifySyllable, "[type:LyricifySyllable]\n[offset:100]\n[4]a(1000,100)", [.consumedByCanonicalParser], [100]),
            (.lyricifyLines, "[type:LyricifyLines]\n[offset:100][offset:200]\n[1000,1100]a", [.notConsumed, .notConsumed], [nil, nil]),
            (.lyricifyLines, "[offset:5[type:LyricifyLines]00]\n[1000,1100]a", [.consumedByCanonicalParser], [500]),
            (.krc, "ignored\r\n [offset:50]\r\n[offset:100]\r\n[1000,100]<0,100,0>a", [.notConsumed, .consumedByCanonicalParser], [nil, 100]),
            (.yrc, "[offset:100]\n[1000,100](1000,100,0)a", [.notConsumed], [nil]),
            (.ttml, "<tt xmlns='http://www.w3.org/ns/ttml'><p begin='1s'>[offset:100]</p></tt>", [.notConsumed], [nil])
        ]
        for (type, input, consumption, values) in cases {
            let result = try ParseHelper.parseDetailed(input, rawType: type)
            XCTAssertEqual(result.lyrics, try ParseHelper.parseLyrics(input, rawType: type), "\(type)")
            XCTAssertEqual(result.sourceInfo.offsetDeclarations.map(\.canonicalConsumption), consumption, "\(type)")
            XCTAssertEqual(result.sourceInfo.offsetDeclarations.map(\.canonicalMilliseconds), values, "\(type)")
            XCTAssertEqual(result.sourceInfo.canonicalOffsetConsumption, values.contains(where: { $0 != nil }) ? .consumedByCanonicalParser : .notConsumed)
            for declaration in result.sourceInfo.offsetDeclarations {
                let range = try XCTUnwrap(declaration.range)
                XCTAssertEqual((input as NSString).substring(with: range.nsRange), "[offset:\(declaration.rawValue)]")
            }
        }
    }
    func testSnapshotValueCopiesDoNotRewriteSourceAndLegacyOffsetsRemainUnknown() throws {
        let result = try ParseHelper.parseDetailed("[offset:100]\n[00:01]text", rawType: .lrc)
        var transformed = try XCTUnwrap(result.lyrics)
        if var lines = transformed.lines { OffsetHelper.addOffset(&lines, offset: 500); transformed.lines = lines }
        XCTAssertEqual(result.lyrics?.lines?.first?.startTime, 900)
        XCTAssertEqual(transformed.lines?.first?.startTime, 400)
        XCTAssertEqual(result.source.lines.first?.start, 1)
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(result)) as! [String: Any]
        var info = object["sourceInfo"] as! [String: Any]
        var declarations = info["offsetDeclarations"] as! [[String: Any]]
        for key in ["range", "canonicalConsumption", "canonicalMilliseconds"] { declarations[0].removeValue(forKey: key) }
        info["offsetDeclarations"] = declarations; object["sourceInfo"] = info
        let restored = try JSONDecoder().decode(LyricsParseResult.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(restored.sourceInfo.offsetDeclarations[0].range)
        XCTAssertEqual(restored.sourceInfo.offsetDeclarations[0].canonicalConsumption, .unknown)
        XCTAssertNil(restored.sourceInfo.offsetDeclarations[0].canonicalMilliseconds)
        XCTAssertEqual(restored.sourceInfo.offsetDeclarations[0].rawValue, "100")
    }
}

import Foundation
import XCTest
@testable import LyricifyLyricsHelper

final class SearcherParityTests: XCTestCase {
    func testArtistSubstringUsesOrdinalTextComparison() {
        XCTAssertEqual(CompareHelper.compareArtist(["x écho"], ["e\u{0301}cho", "other"]), .noMatch)
        XCTAssertEqual(CompareHelper.compareArtist(["x abcdef"], ["abcdef", "other"]), .high)
        XCTAssertEqual(CompareHelper.compareArtist(["x ab"], ["ab", "other"]), .medium)
        XCTAssertEqual(CompareHelper.compareArtist(["abcdef x"], ["abcdef", "other"]), .high)
    }

    private func fixture() throws -> JSONValue {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "matching", withExtension: "json", subdirectory: "Fixtures/Searchers"))
        return try JSONValue.parse(Data(contentsOf: url))
    }
    func testNamesAgainstUnmodifiedCSharp() throws {
        for item in try XCTUnwrap(fixture()["names"].arrayValue) {
            let a = item["first"].stringValue, b = item["second"].stringValue
            let actual = CompareHelper.compareName(a, b)
            XCTAssertEqual(actual?.rawValue, item["match"].intValue, "\(String(describing: a)) vs \(String(describing: b))")
            XCTAssertEqual(CompareHelper.getMatchScore(actual), item["score"].intValue)
        }
    }
    func testArtistsAgainstUnmodifiedCSharp() throws {
        for item in try XCTUnwrap(fixture()["artists"].arrayValue) {
            let a = item["first"].arrayValue.map { $0.compactMap(\.stringValue) }, b = item["second"].arrayValue.map { $0.compactMap(\.stringValue) }
            let actual = CompareHelper.compareArtist(a, b)
            XCTAssertEqual(actual?.rawValue, item["match"].intValue, "\(String(describing: a)) vs \(String(describing: b))")
            XCTAssertEqual(CompareHelper.getMatchScore(actual), item["score"].intValue)
        }
    }
    func testDurationBoundariesAgainstUnmodifiedCSharp() throws {
        for item in try XCTUnwrap(fixture()["durations"].arrayValue) {
            let actual = CompareHelper.compareDuration(item["first"].intValue, item["second"].intValue)
            XCTAssertEqual(actual?.rawValue, item["match"].intValue)
            XCTAssertEqual(CompareHelper.getMatchScore(actual), item["score"].intValue)
        }
    }
    func testWeightedTrackMatchesAgainstUnmodifiedCSharp() throws {
        let original = TrackMultiArtistMetadata(title: "North Star", artists: ["A", "B"], album: "Field", albumArtists: ["A", "B"], durationMs: 100000)
        for item in try XCTUnwrap(fixture()["tracks"].arrayValue) {
            let candidate = SpotifySearchResult(title: item["title"].stringValue!, artists: item["artists"].arrayValue!.compactMap(\.stringValue), album: item["album"].stringValue!, durationMs: item["durationMs"].intValue, id: "synthetic")
            XCTAssertEqual(CompareHelper.compareTrack(original, candidate).rawValue, item["match"].intValue, "\(item)")
        }
    }
    func testArtistAliasTableAndExactCaseLookup() throws {
        let data = try fixture()
        XCTAssertEqual(ArtistHelper.artistNamePairs.count, data["artistAliasCount"].intValue)
        for item in data["aliases"].arrayValue! { XCTAssertEqual(ArtistHelper.chineselizeArtist(item["input"].stringValue), item["output"].stringValue) }
        XCTAssertEqual(CompareHelper.MatchType.allCases.map(\.rawValue), [100, 99, 95, 90, 70, 30, 10, -1])
    }
}

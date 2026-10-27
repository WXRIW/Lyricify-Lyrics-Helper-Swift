import Foundation
import XCTest
@testable import LyricifyLyricsHelper

final class SearcherTests: XCTestCase {
    func testBaseSearchRetriesOnlyTheTwoUpstreamQueryLevels() async throws {
        let searcher = QuerySearcher([[], [song("best")]])
        let track = TrackMetadata(title: "North - Star (feat. B)", artist: "A, B", album: "Field", durationMs: 100000)
        let values = try await searcher.searchForResults(track)
        XCTAssertEqual(values.count, 1)
        let queries = await searcher.snapshot()
        XCTAssertEqual(queries, ["North Star (feat. B) A B Field", "North Star A B"])
        XCTAssertNotNil(values.first?.matchType)
    }
    func testFullSearchAppendsDuplicatesAndKeepsEqualScoreSourceOrder() async throws {
        let searcher = QuerySearcher([[song("a"), song("b")], [song("a")]])
        let values = try await searcher.searchForResults(TrackMetadata(title: "North Star", artist: "A", album: "Field", durationMs: 100000), fullSearch: true)
        XCTAssertEqual(values.compactMap { ($0 as? SpotifySearchResult)?.id }, ["a", "b", "a"])
        let count = await searcher.snapshot().count; XCTAssertEqual(count, 2)
    }
    func testMinimumMatchRepeatsFullSearchAndRejectsInsufficientMatch() async throws {
        let bad = song("bad", title: "Unrelated", artists: ["Z"], album: "Other", duration: 1)
        let searcher = QuerySearcher([[bad], [bad], [song("best")]])
        let value = try await searcher.searchForResult(TrackMetadata(title: "North Star", artist: "A", album: "Field", durationMs: 100000), minimumMatch: .perfect)
        XCTAssertEqual((value as? SpotifySearchResult)?.id, "best")
        let count = await searcher.snapshot().count; XCTAssertEqual(count, 3)
        let rejected = QuerySearcher([[bad], [bad], [bad]])
        let none = try await rejected.searchForResult(TrackMetadata(title: "North Star", artist: "A", album: "Field", durationMs: 100000), minimumMatch: .medium)
        XCTAssertNil(none)
    }
    func testSameQueryDoesNotIssueARepeatedRetry() async throws {
        let searcher = QuerySearcher([[]])
        let result = try await searcher.searchForResults(TrackMetadata(title: "North Star"), fullSearch: true)
        XCTAssertTrue(result.isEmpty)
        let queries = await searcher.snapshot(); XCTAssertEqual(queries, ["North Star"])
    }
    func testQQMobileMalformedResultFallsBackToDesktopAndFlattensGroups() async throws {
        var second = qq("2", mid: "mid2"); second["extra"] = "preserved"
        var first = qq("1", mid: "mid1"); first["grp"] = [second]
        let response: JSONValue = ["code": 0, "req_1": ["code": 0, "data": ["body": ["song": ["list": [first]]]]]]
        let mock = SearchQueue([http(["code": 0]), try encoded(response)])
        let searcher = QQMusicSearcher(api: QQMusicAPI(transport: mock))
        let values = try await searcher.searchForResults("North Star")
        XCTAssertEqual(values?.compactMap { ($0 as? QQMusicSearchResult)?.mid }, ["mid1", "mid2"])
        XCTAssertEqual(values?.last?.raw["extra"].stringValue, "preserved")
        XCTAssertTrue((values?.last?.searcher as? QQMusicSearcher) === searcher)
        let requests = await mock.snapshot(); XCTAssertEqual(requests.count, 2)
        let body = try JSONValue.parse(XCTUnwrap(requests[1].httpBody))
        XCTAssertEqual(body["req_1"]["param"]["query"].stringValue, "North Star")
    }
    func testNeteaseRemembersNewEndpointAfter460() async throws {
        let response: JSONValue = ["code": 200, "result": ["songs": [["id": 9, "name": "North Star", "ar": [["name": "A"]], "al": ["name": "Field"], "dt": 100001]]]]
        let mock = SearchQueue([http(["code": -460]), try encoded(response), try encoded(response)])
        let searcher = NeteaseSearcher(api: NeteaseAPI(transport: mock))
        let one = try await searcher.searchForResults("one"), two = try await searcher.searchForResults("two")
        XCTAssertEqual(one?.first?.durationMs, 100001); XCTAssertEqual(two?.first?.title, "North Star")
        let requests = await mock.snapshot()
        XCTAssertEqual(requests.map { $0.url!.path }, ["/api/search/get/web", "/eapi/cloudsearch/pc", "/eapi/cloudsearch/pc"])
    }
    func testKugouGroupsAndSodaTrackFilteringPreserveUnits() async throws {
        let child: JSONValue = ["songname": "Other", "singername": "A、B", "album_name": "Field", "hash": "hash2", "duration": 101]
        var first = child; first["hash"] = "hash1"; first["group"] = [child]
        let kugou = KugouSearcher(api: KugouAPI(transport: SearchQueue([try encoded(["data": ["info": [first]]])])))
        let values = try await kugou.searchForResults("query")
        XCTAssertEqual(values?.compactMap { ($0 as? KugouSearchResult)?.hash }, ["hash1", "hash2"])
        XCTAssertEqual(values?.first?.artists, ["A", "B"]); XCTAssertEqual(values?.first?.durationMs, 101000)
        let item: JSONValue = ["meta": ["item_type": "track"], "entity": ["track": ["id": "soda", "name": "Song", "artists": [["name": "A"]], "album": ["name": "Field"], "duration": 101123]], "unknown": true]
        let mock = SearchQueue([try encoded(["result_groups": [["data": [["meta": ["item_type": "album"]], item]]]])])
        let soda = try await SodaMusicSearcher(api: SodaMusicAPI(transport: mock)).searchForResults("query")
        XCTAssertEqual(soda?.count, 1); XCTAssertEqual(soda?.first?.durationMs, 101123); XCTAssertEqual(soda?.first?.raw["unknown"].boolValue, true)
    }
    func testAppleUsesTwentyCandidatesAndSourceArtistSplitting() async throws {
        let item: JSONValue = ["id": "apple", "attributes": ["name": "Song", "artistName": "A, B & C", "albumName": "Field", "durationInMillis": 100123]]
        let mock = SearchQueue([try encoded(["results": ["songs": ["data": [item]]]])])
        let api = AppleMusicAPI(transport: mock, accessToken: try jwt())
        try await api.setStorefrontCache("us", language: "en-US")
        let values = try await AppleMusicSearcher(api: api).searchForResults("query")
        XCTAssertEqual(values?.first?.artists, ["A", "B", "C"]); XCTAssertEqual(values?.first?.durationMs, 100123)
        let requests = await mock.snapshot(); XCTAssertEqual(query(requests[0])["limit"], "20")
    }
    func testLRCLIBHalfSplitThenOriginalKeywordFallback() async throws {
        let item: JSONValue = ["id": 1, "trackName": "North Star", "artistName": "A, B & C feat. D ft. E", "albumName": "Field", "duration": .number(100.125)]
        let mock = SearchQueue([http([]), try encoded([item])])
        let values = try await LRCLIBSearcher(api: LRCLIBAPI(transport: mock)).searchForResults("North Star A B")
        XCTAssertEqual(values?.first?.artists, ["A", "B", "C", "D", "E"]); XCTAssertEqual(values?.first?.durationMs, 100125)
        let requests = await mock.snapshot()
        XCTAssertEqual(query(requests[0])["track_name"], "North Star"); XCTAssertEqual(query(requests[0])["artist_name"], "A B")
        XCTAssertEqual(query(requests[1])["track_name"], "North Star A B"); XCTAssertNil(query(requests[1])["artist_name"])
    }
    func testLRCLIBRetriesFullQueryAfterFirstRequestFailure() async throws {
        let item: JSONValue = ["id": 1, "trackName": "North Star", "artistName": "A", "albumName": "Field", "duration": 100]
        for failure in [HTTPResponse(data: Data("failed".utf8), statusCode: 500), HTTPResponse(data: Data("not-json".utf8))] {
            let mock = SearchQueue([failure, try encoded([item])])
            let values = try await LRCLIBSearcher(api: LRCLIBAPI(transport: mock)).searchForResults("North Star A")
            XCTAssertEqual(values?.first?.title, "North Star")
            let requests = await mock.snapshot()
            XCTAssertEqual(requests.count, 2)
            if requests.count == 2 {
                XCTAssertEqual(query(requests[1])["track_name"], "North Star A")
                XCTAssertNil(query(requests[1])["artist_name"])
            }
        }
    }
    func testMusixmatchDirectMatchUsesConfidenceAndSecondsWithoutBaseRetry() async throws {
        let item: JSONValue = ["track_id": 7, "track_name": "Song", "artist_name": "A feat. B & C", "album_name": "Field", "track_length": 100, "track_isrc": "synthetic", "commontrack_vanity_id": "A/Song"]
        let mock = SearchQueue([try encoded(["message": ["header": ["status_code": 200, "confidence": 950], "body": ["track": item]]])])
        let api = MusixmatchAPI(transport: mock, options: fastMusix()); await api.setUserToken("synthetic")
        let value = try await MusixmatchSearcher(api: api).searchForResult(TrackMetadata(title: "Song", artist: "A", album: "Field", durationMs: 100999), minimumMatch: .perfect)
        XCTAssertNil(value)
        let requests = await mock.snapshot(); XCTAssertEqual(requests.count, 1); XCTAssertEqual(query(requests[0])["q_duration"], "100")
        let result = try MusixmatchSearchResult(track: item)
        XCTAssertEqual(result.artists, ["A", "B", "C"]); XCTAssertEqual(result.durationMs, 100000); XCTAssertEqual(result.vanityID, "A/Song")
        XCTAssertEqual([1001, 1000, 950, 949, 900, 750, 600, 400, 200, 199].map(MusixmatchSearcher.confidence), [.veryHigh, .perfect, .veryHigh, .high, .high, .prettyHigh, .medium, .low, .veryLow, .noMatch])
    }
    func testMusixmatchCandidateSearchScoresOriginalWeightsAndPreservesUnknownFields() async throws {
        let first: JSONValue = ["track_id": 1, "track_name": "Wrong", "artist_name": "Z", "album_name": "Other", "track_length": 50]
        let second: JSONValue = ["track_id": 2, "track_name": "North Star", "artist_name": "A", "album_name": "Field", "track_length": 100, "extra": true]
        let mock = SearchQueue([try encoded(["message": ["header": ["status_code": 200], "body": ["track_list": [["track": first], ["track": second]]]]])])
        let api = MusixmatchAPI(transport: mock, options: fastMusix()); await api.setUserToken("synthetic")
        let result = try await MusixmatchSearcher(api: api).searchForResultsAsync(track: "North Star", artist: "A", durationMs: 100000)
        XCTAssertEqual(result.compactMap { ($0 as? MusixmatchSearchResult)?.id }, [2, 1]); XCTAssertEqual(result.first?.raw["extra"].boolValue, true)
    }
    func testSpotifyDirectQueryAliasAndRawCandidatePreservation() async throws {
        let raw: JSONValue = ["data": ["uri": "spotify:track:synthetic", "name": "North Star", "artists": ["items": [["profile": ["name": "Jay Chou"]]]], "albumOfTrack": ["name": "Field"], "duration": ["totalMilliseconds": 100001]], "extra": 7]
        let mock = SearchQueue([try encoded(["data": ["searchV2": ["tracks": ["items": [raw]]]]])])
        let searcher = SpotifySearcher(api: SpotifyAPI(transport: mock, accessToken: "synthetic"))
        let values = try await searcher.searchForResults(TrackMetadata(title: "North Star", artist: "Jay Chou", album: "Field", durationMs: 100001), fullSearch: true)
        XCTAssertEqual(values.first?.artists, ["周杰倫"]); XCTAssertEqual(values.first?.raw["extra"].intValue, 7)
        let requests = await mock.snapshot(); XCTAssertEqual(requests.count, 1)
        let variables = try JSONValue.parse(Data(query(requests[0])["variables"]!.utf8))
        XCTAssertEqual(variables["searchTerm"].stringValue, "North Star Jay Chou"); XCTAssertEqual(variables["limit"].intValue, 20)
    }
    func testSpotifyAuthenticationErrorIsNotAnEmptyResult() async throws {
        let searcher = SpotifySearcher(api: SpotifyAPI(transport: SearchQueue([])))
        do { _ = try await searcher.searchForResults("query"); XCTFail("Expected missing authentication") }
        catch { guard case .configuration = error as? WebAPIError else { return XCTFail("Unexpected \(error)") } }
    }
    func testCancellationStopsFallbackAcrossAllSearchers() async throws {
        let mock = SearchCancelledTransport()
        let appleAPI = AppleMusicAPI(transport: mock, accessToken: try jwt()); try await appleAPI.setStorefrontCache("us", language: "en-US")
        let musixAPI = MusixmatchAPI(transport: mock, options: fastMusix()); await musixAPI.setUserToken("synthetic")
        let searchers: [any Searcher] = [QQMusicSearcher(api: QQMusicAPI(transport: mock)), NeteaseSearcher(api: NeteaseAPI(transport: mock)), KugouSearcher(api: KugouAPI(transport: mock)), SodaMusicSearcher(api: SodaMusicAPI(transport: mock)), AppleMusicSearcher(api: appleAPI), SpotifySearcher(api: SpotifyAPI(transport: mock, accessToken: "synthetic")), MusixmatchSearcher(api: musixAPI), LRCLIBSearcher(api: LRCLIBAPI(transport: mock))]
        for searcher in searchers {
            do { _ = try await searcher.searchForResults("query"); XCTFail("\(searcher.name) swallowed cancellation") }
            catch { XCTAssertTrue(error is CancellationError, "\(searcher.name): \(error)") }
        }
        let count = await mock.count; XCTAssertEqual(count, 8)
    }
    func testRegistryRetainsConfiguredSearcherInstances() {
        let registry = SearcherHelper()
        XCTAssertEqual(Searchers.allCases.map(\.rawValue), Array(0...7))
        for source in Searchers.allCases {
            XCTAssertEqual(source.getSearcher(using: registry).searcherType, source)
            XCTAssertEqual(source.getNewSearcher().searcherType, source)
        }
        XCTAssertTrue((registry.getSearcher(.qqMusic) as? QQMusicSearcher) === registry.qqMusicSearcher)
    }
    func testMetadataNormalizationSupportsHostProtocolAndPreservesArtistArrays() {
        let host: any ITrackMetadata = HostTrackMetadata()
        let normalized = TrackMultiArtistMetadata(host)
        XCTAssertEqual(normalized.title, "North Star")
        XCTAssertEqual(normalized.artists, ["A", "B,C"])
        XCTAssertEqual(normalized.albumArtists, [""])
        XCTAssertEqual(normalized.durationMs, 0)
        XCTAssertEqual(normalized.language, ["en", "zh"])
        XCTAssertEqual(normalized.isrc, "synthetic")
        let original = TrackMultiArtistMetadata(title: "North Star", artists: ["A, B", "C"], albumArtists: [])
        XCTAssertEqual(TrackMultiArtistMetadata.getTrackMultiArtistMetadata(original), original)
        XCTAssertEqual(TrackMultiArtistMetadata.getTrackMultiArtistMetadata(SpotifyTrackMetadata(track: original, id: "id")), original)
    }
    private func song(_ id: String, title: String = "North Star", artists: [String] = ["A"], album: String = "Field", duration: Int = 100000) -> SpotifySearchResult {
        .init(title: title, artists: artists, album: album, durationMs: duration, id: id)
    }
    private func qq(_ id: String, mid: String) -> JSONValue { ["id": .string(id), "mid": .string(mid), "title": "North Star", "singer": [["name": "A"]], "album": ["title": "Field"], "interval": 100] }
    private func http(_ json: JSONValue) -> HTTPResponse { HTTPResponse(data: try! json.encoded()) }
    private func encoded(_ json: JSONValue) throws -> HTTPResponse { HTTPResponse(data: try json.encoded()) }
    private func query(_ request: URLRequest) -> [String: String] { Dictionary((URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, b in b }) }
    private func fastMusix() -> MusixmatchOptions { var options = MusixmatchOptions(); options.minimumRequestInterval = 0; options.sleep = { _ in }; options.resultRetryCount = 1; return options }
    private func jwt() throws -> String {
        func part(_ value: JSONValue) throws -> String { try value.encoded().base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
        return try part(["alg": "ES256", "kid": "WebPlayKid"]) + "." + part(["iss": "AMPWebPlay", "exp": 9999999999]) + ".signature"
    }
}

private struct HostTrackMetadata: ITrackMetadata {
    let title: String? = "North Star", artist: String? = "A, B,C", album: String? = "Field", albumArtist: String? = nil
    let durationMs: Int? = 0, isrc: String? = "synthetic", language: [String]? = ["en", "zh"]
}

private actor QuerySearcher: Searcher {
    nonisolated let name = "fixture", displayName = "Fixture", searcherType = Searchers.spotify
    private var responses: [[any SearchResult]]
    private var queries: [String] = []
    init(_ responses: [[any SearchResult]]) { self.responses = responses }
    func searchForResults(_ query: String) async throws -> [any SearchResult]? {
        queries.append(query)
        guard !responses.isEmpty else { throw WebAPIError.invalidResponse("Unexpected query") }
        return responses.removeFirst()
    }
    func snapshot() -> [String] { queries }
}
private actor SearchQueue: HTTPTransport {
    private var responses: [HTTPResponse]
    private var requests: [URLRequest] = []
    init(_ responses: [HTTPResponse]) { self.responses = responses }
    func send(_ request: URLRequest) async throws -> HTTPResponse {
        requests.append(request)
        guard !responses.isEmpty else { throw WebAPIError.invalidResponse("Unexpected request") }
        return responses.removeFirst()
    }
    func snapshot() -> [URLRequest] { requests }
}
private actor SearchCancelledTransport: HTTPTransport {
    private(set) var count = 0
    func send(_ request: URLRequest) async throws -> HTTPResponse { count += 1; throw CancellationError() }
}

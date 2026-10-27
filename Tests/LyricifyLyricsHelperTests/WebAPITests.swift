import Foundation
import XCTest
@testable import LyricifyLyricsHelper

final class WebAPITests: XCTestCase {
    func testJSONPreservesIntegerIdentifiersNullAndUnknownFields() throws {
        let raw = Data(#"{"id":9007199254740993,"max":18446744073709551615,"decimal":0.1234567890123456789,"nil":null,"extra":{"array":[false," x "]}}"#.utf8)
        let value = try JSONValue.parse(raw)
        XCTAssertEqual(value["id"].stringValue, "9007199254740993")
        XCTAssertEqual(value["max"].stringValue, "18446744073709551615")
        XCTAssertTrue(value.contains("nil")); XCTAssertFalse(value.contains("missing"))
        XCTAssertEqual(value["extra"]["array"][1].stringValue, " x ")
        XCTAssertEqual(try JSONValue.parse(value.encoded()), value)
    }
    func testLRCLIBEncodesUnicodeReservedCharactersAndSeconds() async throws {
        let mock = WebQueueTransport([response(#"[{"id":1,"syncedLyrics":null,"plainLyrics":"hello","instrumental":false,"unknown":42}]"#)])
        let value = try await LRCLIBAPI(transport: mock).search(trackName: "a&b 中文", artistName: "A/B", duration: 123.5)
        let recorded = await mock.snapshot()
        let request = try XCTUnwrap(recorded.first)
        XCTAssertEqual(query(request)["track_name"], "a&b 中文")
        XCTAssertEqual(query(request)["artist_name"], "A/B")
        XCTAssertEqual(query(request)["duration"], "123.5")
        XCTAssertEqual(value[0]["unknown"].intValue, 42)
    }
    func testLRCLIBFreeTextSearchUsesQWithoutRestrictingTrackName() async throws {
        let mock = WebQueueTransport([response("[]")])
        _ = try await LRCLIBAPI(transport: mock).search(query: "Song A&B 中文 Artist")
        let requests = await mock.snapshot()
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.url?.path, "/api/search")
        XCTAssertEqual(query(request), ["q": "Song A&B 中文 Artist"])
    }
    func testLRCLIBGetEndpointsAndHTTPFailureAreDistinctFromEmpty() async throws {
        let mock = WebQueueTransport([response("{}"), response("{}"), response("{}", status: 404)])
        let api = LRCLIBAPI(transport: mock)
        _ = try await api.get(trackName: "Title", artistName: "Artist", albumName: "Album")
        _ = try await api.getByID(7)
        do { _ = try await api.getByID(8); XCTFail("Expected HTTP status") }
        catch { XCTAssertEqual(error as? WebAPIError, .httpStatus(404)) }
        let requests = await mock.snapshot()
        XCTAssertEqual(requests[0].url?.path, "/api/get")
        XCTAssertEqual(requests[1].url?.path, "/api/get/7")
    }
    func testKugouQueriesKeepMillisecondsAndDownloadIdentity() async throws {
        let mock = WebQueueTransport([response("{}"), response("{}"), response(#"{"content":"encoded","extra":7}"#)])
        let api = KugouAPI(transport: mock)
        _ = try await api.getSearchSong(keywords: "A+B")
        _ = try await api.getSearchLyrics(keywords: "Song", duration: 123456, hash: "abc")
        let value = try await api.getEncryptedLyrics(id: "9", accessKey: "synthetic")
        XCTAssertEqual(value, "encoded")
        let requests = await mock.snapshot()
        XCTAssertEqual(query(requests[0])["keyword"], "A+B")
        XCTAssertEqual(query(requests[1])["duration"], "123456")
        XCTAssertEqual(query(requests[2])["accesskey"], "synthetic")
    }
    func testQQMobileRequestAndCanonicalResponseKeepGroups() async throws {
        let raw = #"{"code":0,"music.search.SearchCgiService.DoSearchForQQMusicMobile":{"code":0,"data":{"body":{"item_song":[{"mid":"m","name":"<em>Song</em>","grp":[{"name":"<em>Live</em>","unknown":19}],"singer":[{"name":"<em>A</em>"}]}]}}},"extra":true}"#
        let mock = WebQueueTransport([response(raw)])
        let value = try await QQMusicAPI(transport: mock).searchMobile(keyword: "Song")
        XCTAssertEqual(value["req_1"]["data"]["body"]["song"]["list"][0]["name"].stringValue, "Song")
        XCTAssertEqual(value["req_1"]["data"]["body"]["song"]["list"][0]["grp"][0]["name"].stringValue, "Live")
        XCTAssertEqual(value["req_1"]["data"]["body"]["song"]["list"][0]["grp"][0]["unknown"].intValue, 19)
        XCTAssertTrue(value["extra"].boolValue == true)
        let recorded = await mock.snapshot()
        let request = try XCTUnwrap(recorded.first)
        let body = try JSONValue.parse(XCTUnwrap(request.httpBody))
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")
        XCTAssertEqual(body["comm"]["v"].stringValue, "20080508")
        XCTAssertFalse(body["comm"].contains("cv"))
        XCTAssertEqual(body["music.search.SearchCgiService.DoSearchForQQMusicMobile"]["param"]["ein"].intValue, 30)
    }
    func testQQNonLyricsEndpointsUsePaginationAndDecodeJSONP() async throws {
        let mock = WebQueueTransport(Array(repeating: response("{}"), count: 6) + [response(#"getOneSongInfoCallback({"id":1})"#), response(#"MusicJsonCallback_lrc({"lyric":"WzAwOjAxXWhlbGxv","trans":""})"#), response(#"{"code":0,"req":{"code":0,"data":{"sip":["https://cdn/"]}},"req_0":{"code":0,"data":{"midurlinfo":[{"purl":"song.m4a"}]}}}"#)])
        let api = QQMusicAPI(transport: mock)
        _ = try await api.search(keyword: "A", searchType: .album)
        _ = try await api.getAlbum(albumMid: "album")
        _ = try await api.getAlbumSongList(mid: "album", page: 2, pageSize: 30)
        _ = try await api.getSingerSongs(singerMid: "artist", page: 3, pageSize: 5)
        _ = try await api.getToplist(period: "2026-10-23")
        _ = try await api.getPlaylist(playlistID: "playlist")
        let song = try await api.getSong(id: "123")
        let lyric = try await api.getLyric(songMid: "mid")
        let link = try await api.getSongLink(songMid: "mid")
        XCTAssertEqual(song["id"].intValue, 1)
        XCTAssertEqual(lyric["lyric"].stringValue, "[00:01]hello")
        XCTAssertEqual(link, "https://cdn/song.m4a")
        let requests = await mock.snapshot()
        let album = try JSONValue.parse(XCTUnwrap(requests[2].httpBody))
        let singer = try JSONValue.parse(XCTUnwrap(requests[3].httpBody))
        XCTAssertEqual(album["albumSonglist"]["param"]["begin"].intValue, 30)
        XCTAssertEqual(singer["singer"]["param"]["sin"].intValue, 10)
        XCTAssertEqual(form(requests[6])["songid"], "123")
    }
    func testQQRawXMLRetainsResponseAndAcceptsPlainLRC() async throws {
        let raw = "<root><content><![CDATA[[00:01]hello]]></content><contentts><![CDATA[[00:01]译文]]></contentts></root>"
        let api = QQMusicAPI(transport: WebQueueTransport([response(raw)]))
        let loaded = try await api.getLyrics(id: "123")
        let result = try XCTUnwrap(loaded)
        XCTAssertEqual(result.lyrics, "[00:01]hello"); XCTAssertEqual(result.translation, "[00:01]译文"); XCTAssertEqual(result.rawXML, raw)
    }
    func testNeteaseRSAAndWEAPIKnownVector() throws {
        let expected = "35701388baf89fed412e11269b9c76625d095ecaf17f03fa018abe19ea2d38b949debf242ee39a71ca1f6cda71b1b86a45aa909ee27f7e78e267d34e732f0de948206c3340a788d0003372183e2f753c1f78b66ac23d134ac1fc9b993156520ea826b8aa89a962d4491b4b8d7e08738e1da9b07aa39bf4a7ef0b1c210728cd52"
        let fields = try NeteaseWire.prepareWEAPI(fields: ["id": "123", "csrf_token": ""], secretKey: "0123456789abcdef")
        XCTAssertEqual(fields["encSecKey"], expected)
        let encoded = try XCTUnwrap(Data(base64Encoded: XCTUnwrap(fields["params"])))
        let first = try LyricsCrypto.aes(encoded, key: Data("0123456789abcdef".utf8), iv: Data("0102030405060708".utf8), decrypt: true, ecb: false)
        let inner = try XCTUnwrap(Data(base64Encoded: first))
        let plain = try LyricsCrypto.aes(inner, key: Data("0CoJUm6Qyw8W8jud".utf8), iv: Data("0102030405060708".utf8), decrypt: true, ecb: false)
        XCTAssertEqual(try JSONValue.parse(plain)["id"].stringValue, "123")
    }
    func testNeteaseEAPISignatureAndAllPublicRoutes() async throws {
        let mock = WebQueueTransport(Array(repeating: response(#"{"code":200,"songs":[{"id":7,"extra":true}],"data":[{"id":7,"url":"u"}]}"#), count: 8))
        let api = NeteaseAPI(transport: mock, now: { Date(timeIntervalSince1970: 10) }, secretKey: "0123456789abcdef")
        _ = try await api.search(keyword: "a&b", searchType: .playlist)
        _ = try await api.searchNew(keyword: "Song")
        let datum = try await api.getDatum(songIDs: ["7"])
        let songs = try await api.getSongs(songIDs: ["7"])
        _ = try await api.getAlbum(albumID: "8")
        _ = try await api.getPlaylist(playlistID: "9")
        _ = try await api.getLyric(songID: "7")
        _ = try await api.getLyricNew(songID: "7")
        XCTAssertEqual(datum["7"]?["url"].stringValue, "u"); XCTAssertEqual(songs["7"]?["extra"].boolValue, true)
        let requests = await mock.snapshot()
        XCTAssertEqual(query(requests[0])["type"], "1000")
        XCTAssertEqual(requests[1].url?.path, "/eapi/cloudsearch/pc")
        XCTAssertEqual(requests[7].url?.path, "/eapi/song/lyric/v1")
        let encoded = try LyricsCrypto.data(hex: XCTUnwrap(form(requests[7])["params"]))
        let plain = String(decoding: try LyricsCrypto.aes(encoded, key: Data("e82ckenh8dichen8".utf8), decrypt: true), as: UTF8.self)
        let parts = plain.components(separatedBy: "-36cd479b6b5-")
        XCTAssertEqual(parts.count, 3); XCTAssertEqual(parts[0], "/api/song/lyric/v1")
        XCTAssertEqual(parts[2], LyricsCrypto.md5(Data("nobody\(parts[0])use\(parts[1])md5forencrypt".utf8)).lowercased())
        XCTAssertEqual(try JSONValue.parse(Data(parts[1].utf8))["yv"].stringValue, "0")
    }
    func testNeteaseSearchNewExposesCanonicalSongFieldsWithoutLosingRaw() async throws {
        let raw = #"{"code":200,"result":{"songs":[{"id":7,"name":"Song","ar":[{"name":"Artist"}],"al":{"name":"Album"},"dt":12345,"alia":["Alias"],"extra":true},{"id":8,"ar":[{"name":"Fallback"}],"artists":[{"name":"Existing"}],"album":null,"al":{"name":"Raw"}}]}}"#
        let api = NeteaseAPI(transport: WebQueueTransport([response(raw)]))
        let result = try await api.searchNew(keyword: "Song")
        let first = result["result"]["songs"][0]
        XCTAssertEqual(first["artists"], first["ar"])
        XCTAssertEqual(first["album"], first["al"])
        XCTAssertEqual(first["duration"].intValue, 12345)
        XCTAssertEqual(first["alias"], first["alia"])
        XCTAssertEqual(first["extra"].boolValue, true)
        let second = result["result"]["songs"][1]
        XCTAssertEqual(second["artists"][0]["name"].stringValue, "Existing")
        XCTAssertTrue(second.contains("album")); XCTAssertTrue(second["album"].isNull)
        XCTAssertEqual(second["al"]["name"].stringValue, "Raw")
    }
    func testSodaSearchIdentityAndSEODetailProjection() async throws {
        let mock = WebQueueTransport([response("{}"), response(#"{"seo_track":{"track":{"id":"1"},"track_player":{"lyrics":"raw"}},"extra":42}"#)])
        let api = SodaMusicAPI(transport: mock, now: { Date(timeIntervalSince1970: 1) }, deviceID: "device", installID: "install")
        _ = try await api.search(keyword: "Search")
        let value = try await api.getDetail(id: "1")
        XCTAssertEqual(value["track"]["id"].stringValue, "1"); XCTAssertEqual(value["extra"].intValue, 42)
        let requests = await mock.snapshot()
        XCTAssertEqual(query(requests[0])["iid"], "install"); XCTAssertEqual(query(requests[0])["_rticket"], "1000")
        XCTAssertEqual(requests[1].url?.path, "/luna/h5/seo_track")
    }
    func testAppleLocaleRawFallbackAndNoTrim() async throws {
        let raw = "  <tt begin=\"1\" end=\"2\">源</tt>  "
        let container: JSONValue = ["data": [["relationships": ["lyrics": ["data": [["attributes": ["ttml": .string(raw), "extra": true]]]]]]]]
        let mock = WebQueueTransport([HTTPResponse(data: try container.encoded())])
        let api = AppleMusicAPI(transport: mock, mediaUserToken: "synthetic-user", accessToken: try jwt(), storefrontPolicy: .requireAuthenticated)
        try await api.setStorefrontCache("cn", language: "zh-Hans-CN")
        let text = try await api.getTTML(songID: "1", locale: "en-GB")
        XCTAssertEqual(text, raw)
        let recorded = await mock.snapshot()
        let request = try XCTUnwrap(recorded.first)
        XCTAssertEqual(query(request)["l"], "en-GB"); XCTAssertEqual(request.url?.path, "/v1/catalog/cn/songs/1")
        XCTAssertEqual(request.value(forHTTPHeaderField: "media-user-token"), "synthetic-user")
        XCTAssertNil(request.value(forHTTPHeaderField: "Music-User-Token"))
    }
    func testAppleWhitespaceLocalizationsDoNotHideUsableRawTTML() {
        let raw = "  <tt begin=\"1\" end=\"2\">源</tt>  "
        let fieldFallback: JSONValue = ["data": [["relationships": ["syllable-lyrics": ["data": [["attributes": [
            "ttmlLocalizations": " \n\t", "ttml": .string(raw)
        ]]]]]]]]
        XCTAssertEqual(AppleMusicAPI.rawTTML(in: fieldFallback), raw)

        let relationFallback: JSONValue = ["data": [["relationships": [
            "syllable-lyrics": ["data": [["attributes": ["ttmlLocalizations": " \n", "ttml": "\t"]]]],
            "lyrics": ["data": [["attributes": ["ttml": .string(raw)]]]]
        ]]]]
        XCTAssertEqual(AppleMusicAPI.rawTTML(in: relationFallback), raw)
        XCTAssertNil(AppleMusicAPI.rawTTML(in: ["ttml": " \n\t"]))
    }
    func testAppleWebTokenExtractionAndStorefrontInitialization() async throws {
        let token = try jwt()
        let mock = WebQueueTransport([response("<script src=\"/assets/index-test.js\"></script>"), response("let token = '\(token)';"), response(#"{"data":[{"id":"jp","type":"storefronts","attributes":{"defaultLanguageTag":"ja-JP"}}]}"#), response(#"{"results":{"songs":{"data":[]}}}"#)])
        let api = AppleMusicAPI(transport: mock, mediaUserToken: "synthetic-user", storefrontPolicy: .requireAuthenticated)
        _ = try await api.search(keyword: "Song")
        let requests = await mock.snapshot()
        XCTAssertEqual(requests.count, 4)
        XCTAssertEqual(query(requests[3])["l"], "ja-JP")
        XCTAssertEqual(requests[3].url?.path, "/v1/catalog/jp/search")
        let stored = await api.getAccessToken(); XCTAssertEqual(stored, token)
    }
    func testAppleAccountChangeDiscardsLateStorefront() async throws {
        let mock = WebSuspendedTransport()
        let api = AppleMusicAPI(transport: mock, mediaUserToken: "old", accessToken: try jwt(), storefrontPolicy: .requireAuthenticated)
        let pending = Task { try await api.search(keyword: "Song") }
        await mock.waitForRequest()
        await api.setMediaUserToken("new")
        await mock.finish(response(#"{"data":[{"id":"jp","attributes":{"defaultLanguageTag":"ja-JP"}}]}"#))
        do { _ = try await pending.value; XCTFail("Late account response must be cancelled") } catch { XCTAssertTrue(error is CancellationError) }
        let storefront = await api.getStorefront(); XCTAssertEqual(storefront, "us")
    }
    func testAppleStrictStorefrontDoesNotUseAnonymousUSFallback() async throws {
        let api = AppleMusicAPI(transport: WebQueueTransport([]), storefrontPolicy: .requireAuthenticated)
        do { _ = try await api.search(keyword: "Song"); XCTFail("Expected configuration error") }
        catch { guard case .configuration = error as? WebAPIError else { return XCTFail("Unexpected \(error)") } }
    }
    func testAppleConcurrentRequestsShareStorefrontRefresh() async throws {
        let mock = WebFirstRequestGate()
        let api = AppleMusicAPI(transport: mock, mediaUserToken: "synthetic", accessToken: try jwt(), storefrontPolicy: .requireAuthenticated)
        let first = Task { try await api.search(keyword: "first") }
        await mock.waitForRequest()
        let second = Task { try await api.search(keyword: "second") }
        await Task.yield()
        await mock.finish(response(#"{"data":[{"id":"jp","type":"storefronts","attributes":{"defaultLanguageTag":"ja-JP"}}]}"#))
        _ = try await first.value; _ = try await second.value
        let requests = await mock.snapshot()
        XCTAssertEqual(requests.filter { $0.url?.path == "/v1/me/storefront" }.count, 1)
        XCTAssertEqual(requests.filter { $0.url?.path == "/v1/catalog/jp/search" }.count, 2)
    }
    func testStrictAppleRegionRejectsMissingTypeAndMultipleAccounts() async throws {
        for raw in [#"{"data":[{"id":"us"}]}"#, #"{"data":[{"id":"us","type":"storefronts"},{"id":"jp","type":"storefronts"}]}"#] {
            let mock = WebQueueTransport([response(raw)])
            let api = AppleMusicAPI(transport: mock, mediaUserToken: "synthetic", accessToken: try jwt(), storefrontPolicy: .requireAuthenticated)
            do { _ = try await api.search(keyword: "Song"); XCTFail("Region must remain unresolved") }
            catch { XCTAssertEqual(error as? WebAPIError, .invalidResponse("Apple storefront")) }
            let requests = await mock.snapshot(); XCTAssertEqual(requests.count, 1)
        }
    }
    func testMusixmatchRenewUsesNewTokenAndRelatedSearchResult() async throws {
        let mock = WebQueueTransport([response(#"{"message":{"header":{"status_code":401,"hint":"renew"}}}"#), response(#"{"message":{"header":{"status_code":200},"body":{"user_token":"new-token"}}}"#), response(#"{"message":{"header":{"status_code":200},"body":{"track_list":[{"track":{"track_id":5,"track_name":"Song","artist_name":"Artist","extra":1}}]}}}"#)])
        let api = MusixmatchAPI(transport: mock, options: fastMusixOptions())
        await api.setUserToken("old-token")
        let result = try await api.searchTracks(track: "Song", artist: "Artist", duration: 123)
        XCTAssertEqual(result.first?["extra"].intValue, 1)
        let requests = await mock.snapshot()
        XCTAssertEqual(requests.count, 3); XCTAssertEqual(query(requests[2])["usertoken"], "new-token"); XCTAssertEqual(query(requests[2])["q_duration"], "123")
    }
    func testMusixmatchCaptchaAnd404DoNotBecomeTransportRetry() async throws {
        let mock = WebQueueTransport([response(#"{"message":{"header":{"status_code":401,"hint":"captcha"}}}"#)])
        let api = MusixmatchAPI(transport: mock, options: fastMusixOptions()); await api.setUserToken("configured")
        do { _ = try await api.getTranslations(trackID: "1"); XCTFail("Expected captcha") } catch { XCTAssertEqual(error as? WebAPIError, .captcha) }
        let count = await mock.snapshot().count; XCTAssertEqual(count, 1)
        let empty = MusixmatchAPI(transport: WebQueueTransport([response(#"{"message":{"header":{"status_code":404},"body":{}}}"#)]), options: fastMusixOptions())
        await empty.setUserToken("configured")
        let result = try await empty.getTranslations(trackID: "1")
        XCTAssertEqual(result["message"]["header"]["status_code"].intValue, 404)
    }
    func testMusixmatchValidatesMatchedIDAndVanityAndPreservesRawFields() async throws {
        let bad = #"{"message":{"header":{"status_code":200},"body":{"macro_calls":{"matcher.track.get":{"message":{"body":{"track":{"track_id":99,"commontrack_vanity_id":"wrong"}}}}}}}}"#
        let good = #"{"message":{"header":{"status_code":200},"body":{"macro_calls":{"matcher.track.get":{"message":{"body":{"track":{"track_id":5,"commontrack_vanity_id":"Artist/Song","extra":true}}}}},"extra":"retained"}}}"#
        let mock = WebQueueTransport([response(bad), response(good)])
        var options = fastMusixOptions(); options.resultRetryCount = 2; options.useDesktop(); options.minimumRequestInterval = 0; options.sleep = { _ in }; options.resultRetryCount = 2
        let api = MusixmatchAPI(transport: mock, options: options); await api.setUserToken("token")
        let loaded = try await api.getFullLyricsRaw(trackID: "5", expectedVanityID: "/Artist/Song/")
        let raw = try XCTUnwrap(loaded)
        XCTAssertEqual(try JSONValue.parse(Data(raw.utf8))["message"]["body"]["extra"].stringValue, "retained")
        let requests = await mock.snapshot(); XCTAssertEqual(requests.count, 2); XCTAssertEqual(query(requests[0])["app_id"], "web-desktop-app-v1.0")
    }
    func testMusixmatchTreatsWhitespaceVanityAsUnspecified() async throws {
        let good = #"{"message":{"header":{"status_code":200},"body":{"macro_calls":{"matcher.track.get":{"message":{"body":{"track":{"track_id":5,"commontrack_vanity_id":"Artist/Song"}}}}}}}}"#
        let mock = WebQueueTransport([response(good)])
        var options = fastMusixOptions(); options.resultRetryCount = 1
        let api = MusixmatchAPI(transport: mock, options: options); await api.setUserToken("token")
        let loaded = try await api.getFullLyricsRaw(trackID: "5", expectedVanityID: " \t\n")
        XCTAssertNotNil(loaded)
        let requests = await mock.snapshot(); XCTAssertEqual(requests.count, 1)
    }
    func testMusixmatchAccountChangeDiscardsLateToken() async throws {
        let mock = WebSuspendedTransport()
        let controlled = MusixmatchAPI(transport: mock, options: fastMusixOptions())
        let pending = Task { try await controlled.searchTracks(keyword: "Song") }
        await mock.waitForRequest(); await controlled.setUserToken("replacement")
        await mock.finish(response(#"{"message":{"header":{"status_code":200},"body":{"user_token":"stale"}}}"#))
        do { _ = try await pending.value; XCTFail("Expected cancellation") } catch { XCTAssertTrue(error is CancellationError) }
        let token = await controlled.getUserToken(); XCTAssertEqual(token, "replacement")
    }
    func testMusixmatchConcurrentRequestsShareTokenRefresh() async throws {
        let mock = WebFirstRequestGate(following: response(#"{"message":{"header":{"status_code":200},"body":{}}}"#))
        let api = MusixmatchAPI(transport: mock, options: fastMusixOptions())
        let first = Task { try await api.getTranslations(trackID: "1") }
        await mock.waitForRequest()
        let second = Task { try await api.getTranslations(trackID: "2") }
        await Task.yield()
        await mock.finish(response(#"{"message":{"header":{"status_code":200},"body":{"user_token":"shared"}}}"#))
        _ = try await first.value; _ = try await second.value
        let requests = await mock.snapshot()
        XCTAssertEqual(requests.filter { $0.url?.path.hasSuffix("token.get") == true }.count, 1)
        XCTAssertEqual(requests.count, 3)
    }
    func testSpotifyMalformedPathfinderFallsBackAndSkipsBlankFields() async throws {
        let raw = #"{"data":{"searchV2":{"tracks":{"items":[{"data":{"id":" ","name":"Wrong"}},{"data":{"id":"ok","name":"Song","artists":{"items":[{"profile":{"name":" "}},{"profile":{"name":"Artist"}}]}}}]}}}}"#
        let mock = WebQueueTransport([response("invalid-json"), response(raw)])
        let values = try await SpotifyAPI(transport: mock, accessToken: "synthetic").searchTrackCandidates(song: "Song", artist: "Artist")
        XCTAssertEqual(values.map(\.id), ["ok"])
        XCTAssertEqual(values.first?.artistName, "Artist")
        let requests = await mock.snapshot(); XCTAssertEqual(requests.count, 2)
    }
    func testSpotifyRESTFallbackRejectsBlankCandidatesAndArtistNames() async throws {
        let raw = #"{"tracks":{"items":[{"id":" ","name":"Song"},{"id":"id","name":" ","artists":[{"name":"Artist"}]},{"id":"ok","name":"Song","artists":[{"name":" "},{"name":"Artist"}]}]}}"#
        let mock = WebQueueTransport([response("{}", status: 404), response("{}", status: 400), response(raw)])
        let values = try await SpotifyAPI(transport: mock, accessToken: "synthetic").searchTrackCandidates(song: "Song", artist: "Artist")
        XCTAssertEqual(values.map(\.id), ["ok"])
        XCTAssertEqual(values.first?.artistName, "Artist")
    }
    func testSpotifyTOTPAndPathfinderFallback() async throws {
        XCTAssertEqual(SpotifyAPI.generateTOTP(serverTimeSeconds: 59, secret: "12345678901234567890"), "287082")
        let mock = WebQueueTransport([response("{}", status: 404), response("{}", status: 400), response(#"{"tracks":{"items":[{"id":"id","name":"Song","artists":[{"name":"Artist"}],"album":{"name":"Album"},"duration_ms":123000,"extra":true}]}}"#)])
        let result = try await SpotifyAPI(transport: mock, accessToken: "synthetic").searchTrackCandidates(song: "Song", artist: "Artist")
        XCTAssertEqual(result.first?.durationMs, 123000); XCTAssertEqual(result.first?.raw["extra"].boolValue, true)
        let requests = await mock.snapshot(); XCTAssertEqual(requests.count, 3); XCTAssertEqual(requests[2].url?.host, "api.spotify.com")
    }
    func testSpotifyOAuth401RefreshesThroughHostCallback() async throws {
        let tokens = WebTokenRecorder()
        let mock = WebQueueTransport([response("{}", status: 401), response(#"{"lyrics":{"lines":[]}}"#)])
        let api = SpotifyAPI(transport: mock, oauthTokenProvider: { rejected in await tokens.next(rejected) })
        _ = try await api.getLyrics(trackID: "id")
        let requests = await mock.snapshot(), rejections = await tokens.snapshot()
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "Authorization"), "Bearer refreshed")
        XCTAssertEqual(rejections.count, 2); XCTAssertNil(rejections[0]); XCTAssertEqual(rejections[1], "initial")
    }
    func testSpotifyOAuth403DoesNotRefreshWithoutConfiguredCookie() async throws {
        let tokens = WebTokenRecorder(), mock = WebQueueTransport([response("{}", status: 403)])
        let api = SpotifyAPI(transport: mock, oauthTokenProvider: { rejected in await tokens.next(rejected) })
        do { _ = try await api.getLyrics(trackID: "id"); XCTFail("Expected 403") } catch { XCTAssertEqual(error as? WebAPIError, .httpStatus(403)) }
        let values = await tokens.snapshot(); XCTAssertEqual(values.count, 1)
    }
    func testSpotifyWebTokenUsesBundledFallbackAndLegacy400Retry() async throws {
        let mock = WebQueueTransport([response(#"{"serverTime":1234567890}"#)] + Array(repeating: response("{}", status: 404), count: 3) + [response("{}", status: 400), response(#"{"serverTime":1234567891}"#), response(#"{"2":[1,2,3]}"#), response(#"{"accessToken":"web-token","accessTokenExpirationTimestampMs":9999999999999,"isAnonymous":false}"#), response(#"{"lyrics":{"lines":[]}}"#)])
        let api = SpotifyAPI(transport: mock, spDc: "other=x; sp_dc=\"synthetic-cookie\"", now: { Date(timeIntervalSince1970: 100) })
        _ = try await api.getLyrics(trackID: "id")
        let requests = await mock.snapshot()
        XCTAssertEqual(requests.count, 9)
        XCTAssertEqual(query(requests[4])["totpVer"], "61")
        XCTAssertEqual(query(requests[7])["reason"], "transport"); XCTAssertEqual(query(requests[7])["ts"], "100")
        XCTAssertEqual(requests[7].value(forHTTPHeaderField: "Cookie"), "sp_dc=synthetic-cookie")
        XCTAssertEqual(requests[8].value(forHTTPHeaderField: "Authorization"), "Bearer web-token")
    }
    func testCallerCancellationAndCredentialChangesDoNotReturnStaleData() async throws {
        let mock = WebSuspendedTransport()
        let controlled = QQMusicAPI(transport: mock)
        let pending = Task { try await controlled.search(keyword: "Song") }
        await mock.waitForRequest(); pending.cancel(); await mock.finish(response("{}"))
        do { _ = try await pending.value; XCTFail("Expected cancellation") } catch { XCTAssertTrue(error is CancellationError) }
    }
    func testSpotifyAccountChangeDiscardsLateCookieRefresh() async throws {
        let mock = WebSuspendedTransport()
        let api = SpotifyAPI(transport: mock, spDc: "old-cookie")
        let pending = Task { try await api.getLyrics(trackID: "id") }
        await mock.waitForRequest(); await api.setSpDc("new-cookie")
        await mock.finish(response(#"{"serverTime":1234567890}"#))
        do { _ = try await pending.value; XCTFail("Expected cancellation") } catch { XCTAssertTrue(error is CancellationError) }
        let token = await api.getAccessToken(); XCTAssertEqual(token, "")
    }
    func testQQDefaultLyricsRepairsLegacyMetadataBeforeDecrypting() async throws {
        let encrypted = "AF20D608000E928EBD4FBB4B00115491A969308F63074B47D336139D396C0CA0"
        let raw = "<!--<root><miniversion=\"1\"/><content><![CDATA[\(encrypted)]]></content><contentts></contentts><contentroma>invalid</contentroma></root>-->"
        let api = QQMusicAPI(transport: WebQueueTransport([response(raw)]))
        let result = try await api.getLyrics(id: "101")
        XCTAssertTrue(result?.lyrics.contains("Interop") == true)
        XCTAssertEqual(result?.rawXML, raw)
    }
    func testResponseSizeLimitAndStatusFailure() async throws {
        let client = WebClient(transport: WebQueueTransport([HTTPResponse(data: Data(repeating: 0, count: 8 * 1024 * 1024 + 1))]))
        do { _ = try await client.response(WebClient.request("https://example.invalid")); XCTFail("Expected size rejection") } catch { XCTAssertEqual(error as? WebAPIError, .responseTooLarge) }
    }

    private func response(_ string: String, status: Int = 200) -> HTTPResponse { HTTPResponse(data: Data(string.utf8), statusCode: status) }
    private func query(_ request: URLRequest) -> [String: String] { Dictionary((URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, b in b }) }
    private func form(_ request: URLRequest) -> [String: String] {
        let string = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        return Dictionary(string.components(separatedBy: "&").map { field in let pair = field.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false); return (String(pair[0]).removingPercentEncoding ?? "", pair.count > 1 ? String(pair[1]).removingPercentEncoding ?? "" : "") }, uniquingKeysWith: { _, b in b })
    }
    private func jwt() throws -> String {
        func part(_ value: JSONValue) throws -> String { try value.encoded().base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
        return try part(["alg": "ES256", "kid": "WebPlayKid"]) + "." + part(["iss": "AMPWebPlay", "exp": 9999999999]) + ".signature"
    }
    private func fastMusixOptions() -> MusixmatchOptions { var options = MusixmatchOptions(); options.minimumRequestInterval = 0; options.sleep = { _ in }; options.requestRetryCount = 3; options.resultRetryCount = 1; return options }
}

private actor WebQueueTransport: HTTPTransport {
    private var responses: [HTTPResponse]
    private var requests: [URLRequest] = []
    init(_ responses: [HTTPResponse]) { self.responses = responses }
    func send(_ request: URLRequest) async throws -> HTTPResponse {
        requests.append(request)
        guard !responses.isEmpty else { throw WebAPIError.invalidResponse("Unexpected mocked request") }
        return responses.removeFirst()
    }
    func snapshot() -> [URLRequest] { requests }
}
private actor WebSuspendedTransport: HTTPTransport {
    private var pending: CheckedContinuation<HTTPResponse, Error>?
    private var started = false
    private var waiter: CheckedContinuation<Void, Never>?
    func send(_ request: URLRequest) async throws -> HTTPResponse {
        started = true; waiter?.resume(); waiter = nil
        return try await withCheckedThrowingContinuation { pending = $0 }
    }
    func waitForRequest() async { if !started { await withCheckedContinuation { waiter = $0 } } }
    func finish(_ response: HTTPResponse) { pending?.resume(returning: response); pending = nil }
}
private actor WebTokenRecorder {
    private var values: [String?] = []
    func next(_ rejected: String?) -> String { values.append(rejected); return rejected == nil ? "initial" : "refreshed" }
    func snapshot() -> [String?] { values }
}
private actor WebFirstRequestGate: HTTPTransport {
    private var pending: CheckedContinuation<HTTPResponse, Error>?
    private var requests: [URLRequest] = []
    private var waiter: CheckedContinuation<Void, Never>?
    private let following: HTTPResponse
    init(following: HTTPResponse = HTTPResponse(data: Data("{}".utf8))) { self.following = following }
    func send(_ request: URLRequest) async throws -> HTTPResponse {
        requests.append(request)
        if requests.count > 1 { return following }
        waiter?.resume(); waiter = nil
        return try await withCheckedThrowingContinuation { pending = $0 }
    }
    func waitForRequest() async { if requests.isEmpty { await withCheckedContinuation { waiter = $0 } } }
    func finish(_ response: HTTPResponse) { pending?.resume(returning: response); pending = nil }
    func snapshot() -> [URLRequest] { requests }
}

import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public struct QQMusicLyricsResponse: Codable, Equatable, Sendable {
    public var lyrics: String
    public var translation: String
    public var pronunciation: String
    public var rawXML: String
    public init(lyrics: String = "", translation: String = "", pronunciation: String = "", rawXML: String = "") {
        self.lyrics = lyrics; self.translation = translation; self.pronunciation = pronunciation; self.rawXML = rawXML
    }
}

public actor QQMusicAPI {
    public enum SearchType: Int, Codable, Sendable { case song = 0, album = 1, playlist = 2 }
    private let client: WebClient
    private let now: @Sendable () -> Date
    private var cookie: String?
    private var generation = 0
    private static let searchModule = "music.search.SearchCgiService"
    private static let mobileKey = "music.search.SearchCgiService.DoSearchForQQMusicMobile"
    public init(transport: any HTTPTransport = URLSessionTransport(), cookie: String? = nil, now: @escaping @Sendable () -> Date = { Date() }) {
        client = WebClient(transport: transport); self.cookie = cookie; self.now = now
    }
    public func setCookie(_ value: String?) { generation += 1; cookie = value }
    public func search(keyword: String, searchType: SearchType = .song) async throws -> JSONValue {
        let type = searchType == .album ? 2 : searchType == .playlist ? 3 : 0
        return try await postJSON("https://u6.y.qq.com/cgi-bin/musicu.fcg", value: ["req_1": module(Self.searchModule, "DoSearchForQQMusicDesktop", ["num_per_page": "20", "page_num": "1", "query": .string(keyword), "search_type": .integer(Int64(type))])], formContentType: true)
    }
    public func searchAlternative(keyword: String) async throws -> JSONValue {
        try await postJSON("https://u6.y.qq.com/cgi-bin/musicu.fcg", value: .object([Self.searchModule: module(Self.searchModule, "DoSearchForQQMusicDesktop", ["num_per_page": 10, "page_num": 1, "query": .string(keyword), "search_type": 0])]), formContentType: true)
    }
    public func searchMobile(keyword: String) async throws -> JSONValue { try await mobile(keyword, count: 30, outputKey: "req_1") }
    public func searchMobileAlternative(keyword: String) async throws -> JSONValue { try await mobile(keyword, count: 10, outputKey: Self.searchModule) }
    private func mobile(_ keyword: String, count: Int, outputKey: String) async throws -> JSONValue {
        let body: JSONValue = .object([
            "comm": ["ct": "11", "v": "20080508", "tmeLoginType": "0", "tmeLoginMethod": "0"],
            Self.mobileKey: module(Self.searchModule, "DoSearchForQQMusicMobile", ["query": .string(keyword), "highlight": 1, "searchid": "", "sub_searchid": 0, "search_type": 0, "nqc_flag": 0, "sin": 0, "ein": 30, "page_num": 1, "num_per_page": .integer(Int64(count)), "cat": 2, "grp": 1, "remoteplace": "", "from": "", "multi_zhida": 1, "sem": 0, "related_data": "", "ambi_data": ""])
        ])
        var result = try await postJSON("https://u6.y.qq.com/cgi-bin/musicu.fcg", value: body, formContentType: true, headers: ["User-Agent": "QQMusic 20080508(android)", "Accept": "*/*"], omitReferer: true)
        var request = result[Self.mobileKey].isNull ? result[outputKey] : result[Self.mobileKey]
        if let songs = request["data"]["body"]["item_song"].arrayValue {
            var data = request["data"], responseBody = data["body"]
            responseBody["song"] = ["list": .array(songs.map(Self.cleanHighlights))]
            data["body"] = responseBody; request["data"] = data
        }
        // Keep the raw alias too: callers can inspect fields the C# response DTO does not declare.
        result[outputKey] = request
        return result
    }
    private static func cleanHighlights(_ value: JSONValue) -> JSONValue {
        switch value {
        case .array(let values): return .array(values.map(cleanHighlights))
        case .object(let dictionary):
            var result = dictionary.mapValues(cleanHighlights)
            for key in ["name", "title", "subtitle"] {
                if case .string(let text) = result[key] {
                    result[key] = .string(text.replacingOccurrences(of: "<em>", with: "").replacingOccurrences(of: "</em>", with: ""))
                }
            }
            return .object(result)
        default: return value
        }
    }
    private func module(_ name: String, _ method: String, _ parameters: JSONValue) -> JSONValue { ["module": .string(name), "method": .string(method), "param": parameters] }
    public func getAlbum(albumMid: String) async throws -> JSONValue { try await postForm("https://c.y.qq.com/v8/fcg-bin/fcg_v8_album_info_cp.fcg", fields: ["albummid": albumMid]) }
    public func getAlbumSongList(mid: String, page: Int = 1, pageSize: Int = 1000) async throws -> JSONValue {
        try validatePage(page, pageSize)
        return try await postJSON("https://u.y.qq.com/cgi-bin/musicu.fcg?g_tk=5381&format=json&inCharset=utf8&outCharset=utf-8", value: ["comm": ["ct": 24, "cv": 10000], "albumSonglist": module("music.musichallAlbum.AlbumSongList", "GetAlbumSongList", ["albumMid": .string(mid), "albumID": 0, "begin": .integer(Int64((page - 1) * pageSize)), "num": .integer(Int64(pageSize)), "order": 2])])
    }
    public func getSingerSongs(singerMid: String, page: Int = 1, pageSize: Int = 20) async throws -> JSONValue {
        try validatePage(page, pageSize)
        return try await postJSON("https://u.y.qq.com/cgi-bin/musicu.fcg", value: ["comm": ["ct": 24, "cv": 0], "singer": module("music.web_singer_info_svr", "get_singer_detail_info", ["sort": 5, "singermid": .string(singerMid), "sin": .integer(Int64((page - 1) * pageSize)), "num": .integer(Int64(pageSize))])])
    }
    public func getToplist(id: Int = 4, page: Int = 1, pageSize: Int = 100, period: String? = nil) async throws -> JSONValue {
        try validatePage(page, pageSize)
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = [4, 27, 62].contains(id) ? "yyyy-MM-dd" : "yyyy-'W'"
        return try await postJSON("https://u.y.qq.com/cgi-bin/musicu.fcg", value: ["detail": module("musicToplist.ToplistInfoServer", "GetDetail", ["topId": .integer(Int64(id)), "offset": .integer(Int64((page - 1) * pageSize)), "num": .integer(Int64(pageSize)), "period": .string(period ?? formatter.string(from: now()))]), "comm": ["ct": 24, "cv": 0]])
    }
    public func getPlaylist(playlistID: String) async throws -> JSONValue {
        try await postForm("https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg", fields: ["disstid": playlistID, "format": "json", "outCharset": "utf8", "type": "1", "json": "1", "utf8": "1", "onlysong": "0", "new_format": "1"])
    }
    public func getSong(id: String) async throws -> JSONValue {
        let key = !id.isEmpty && id.allSatisfy(\.isNumber) ? "songid" : "songmid"
        return try await postForm("https://c.y.qq.com/v8/fcg-bin/fcg_play_single_song.fcg", fields: [key: id, "tpl": "yqq_song_detail", "format": "jsonp", "callback": "getOneSongInfoCallback", "g_tk": "5381", "jsonpCallback": "getOneSongInfoCallback", "loginUin": "0", "hostUin": "0", "outCharset": "utf8", "notice": "0", "platform": "yqq", "needNewCode": "0"])
    }
    /// Returns decoded lyric/trans fields alongside all original response fields.
    public func getLyric(songMid: String) async throws -> JSONValue {
        var value = try await postForm("https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg", fields: ["callback": "MusicJsonCallback_lrc", "pcachetime": String(Int64(now().timeIntervalSince1970 * 1000)), "songmid": songMid, "g_tk": "5381", "jsonpCallback": "MusicJsonCallback_lrc", "loginUin": "0", "hostUin": "0", "format": "jsonp", "inCharset": "utf8", "outCharset": "utf8", "notice": "0", "platform": "yqq", "needNewCode": "0"])
        for key in ["lyric", "trans"] {
            if let encoded = value[key].stringValue, let data = Data(base64Encoded: encoded), let decoded = String(data: data, encoding: .utf8) { value[key] = .string(decoded) }
        }
        return value
    }
    public func getLyricsRaw(id: String) async throws -> String {
        let request = try WebClient.request("https://c.y.qq.com/qqmusic/fcgi-bin/lyric_download.fcg", method: "POST", body: WebClient.form(["version": "15", "miniversion": "82", "lrctype": "4", "musicid": id]), headers: headers(["Content-Type": "application/x-www-form-urlencoded"]))
        let expected = generation
        let value = try await client.string(request)
        try check(expected)
        return value
    }
    public func getLyrics(id: String) async throws -> QQMusicLyricsResponse? {
        try Self.decodeLyrics(try await getLyricsRaw(id: id))
    }
    /// Mirrors QQMusic/Api.cs:GetLyricsAsync without application selection policy.
    private nonisolated static func decodeLyrics(_ raw: String) throws -> QQMusicLyricsResponse? {
        let fields = try QQXMLFields.parse(raw.replacingOccurrences(of: "<!--", with: "").replacingOccurrences(of: "-->", with: ""))
        var response = QQMusicLyricsResponse(rawXML: raw)
        for key in ["content", "contentts", "contentroma"] {
            guard let encoded = fields[key], !encoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let decoded: String
            do { decoded = try LyricsCrypto.decodeQRC(encoded) }
            catch LyricsDecodingError.invalidFormat("hexadecimal") {
                // The reference only considers plaintext LRC after hex-format
                // failure; arbitrary raw QRC/XML is not a fallback format.
                guard TypeHelper.isLyricsType(encoded, type: .lrc) else { continue }
                decoded = encoded
            } catch { continue }
            let lyric: String
            if decoded.contains("<?xml") { lyric = try QQXMLFields.embeddedLyric(decoded) ?? "" }
            else { lyric = decoded }
            guard !lyric.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            // The fixed C# response exposes only Lyrics and Trans. Its roma
            // mapping is traversed but is not assigned to the returned DTO.
            if key == "content" { response.lyrics = lyric }
            else if key == "contentts" { response.translation = lyric }
        }
        return response.lyrics.isEmpty && response.translation.isEmpty ? nil : response
    }
    public func getSongLink(songMid: String) async throws -> String {
        let guid = String((0..<10).map { _ in Character(String(Int.random(in: 0...9))) })
        let value = try await postJSON("https://u.y.qq.com/cgi-bin/musicu.fcg", value: ["req": module("CDN.SrfCdnDispatchServer", "GetCdnDispatch", ["guid": .string(guid), "calltype": "0", "userip": ""]), "req_0": module("vkey.GetVkeyServer", "CgiGetVkey", ["guid": "8348972662", "songmid": [.string(songMid)], "songtype": [1], "uin": "0", "loginflag": 1, "platform": "20"]), "comm": ["uin": 0, "format": "json", "ct": 24, "cv": 0]], formContentType: true)
        guard value["code"].intValue == 0, value["req"]["code"].intValue == 0, value["req_0"]["code"].intValue == 0 else { return "" }
        return (value["req"]["data"]["sip"][0].stringValue ?? "") + (value["req_0"]["data"]["midurlinfo"][0]["purl"].stringValue ?? "")
    }
    private func headers(_ extra: [String: String] = [:]) -> [String: String] {
        var result = ["Referer": "https://c.y.qq.com/"]; if let cookie { result["Cookie"] = cookie }
        return result.merging(extra, uniquingKeysWith: { _, new in new })
    }
    private func postForm(_ endpoint: String, fields: [String: String]) async throws -> JSONValue {
        let expected = generation
        let value = try await client.json(WebClient.request(endpoint, method: "POST", body: WebClient.form(fields), headers: headers(["Content-Type": "application/x-www-form-urlencoded"])))
        try check(expected); return value
    }
    private func postJSON(_ endpoint: String, value: JSONValue, formContentType: Bool = false, headers extra: [String: String] = [:], omitReferer: Bool = false) async throws -> JSONValue {
        let expected = generation
        var requestHeaders = headers(extra.merging(["Content-Type": formContentType ? "application/x-www-form-urlencoded" : "application/json"], uniquingKeysWith: { _, b in b }))
        if omitReferer { requestHeaders.removeValue(forKey: "Referer") }
        let request = try WebClient.request(endpoint, method: "POST", body: value.encoded(), headers: requestHeaders)
        let value = try await client.json(request); try check(expected); return value
    }
    private func check(_ expected: Int) throws { try Task.checkCancellation(); guard generation == expected else { throw CancellationError() } }
    private func validatePage(_ page: Int, _ count: Int) throws {
        guard page > 0, count > 0, !(page - 1).multipliedReportingOverflow(by: count).overflow else { throw WebAPIError.configuration("Invalid pagination") }
    }
}

private enum QQXMLFields {
    static func parse(_ text: String) throws -> [String: String] {
        let root = try QrcXMLUtils.create(text)
        return QrcXMLUtils.recursionFindElement(root, mapping: ["content": "content", "contentts": "contentts", "contentroma": "contentroma"]).mapValues(\.text)
    }
    static func embeddedLyric(_ text: String) throws -> String? {
        let root = try QrcXMLUtils.create(text)
        return QrcXMLUtils.recursionFindElement(root, mapping: ["Lyric_1": "lyric"])["lyric"]?.attributes["LyricContent"]
    }
}

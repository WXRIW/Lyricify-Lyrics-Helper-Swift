import Foundation

public actor NeteaseAPI {
    public enum SearchType: Int, Codable, Sendable { case song = 0, album = 1, playlist = 2 }
    private let client: WebClient
    private let now: @Sendable () -> Date
    private let secretKey: String
    private var cookie: String
    private var generation = 0
    private static let defaultCookie = "os=pc;osver=Microsoft-Windows-10-Professional-build-16299.125-64bit;appver=2.0.3.131777;channel=netease;__remember_me=true"
    public init(transport: any HTTPTransport = URLSessionTransport(), cookie: String? = nil, now: @escaping @Sendable () -> Date = { Date() }, secretKey: String? = nil) {
        client = WebClient(transport: transport); self.now = now; self.cookie = cookie ?? Self.defaultCookie
        let alphabet = Array("0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
        self.secretKey = secretKey ?? String((0..<16).map { _ in alphabet.randomElement()! })
    }
    public func setCookie(_ value: String?) { generation += 1; cookie = value ?? Self.defaultCookie }
    public func search(keyword: String, searchType: SearchType = .song) async throws -> JSONValue {
        let type = searchType == .album ? "10" : searchType == .playlist ? "1000" : "1"
        let expected = generation
        let value = try await client.json(WebClient.request("https://music.163.com/api/search/get/web", query: ["csrf_token": "", "hlpretag": "", "hlposttag": "", "s": keyword, "type": type, "offset": "0", "total": "true", "limit": "20"], headers: headers))
        try check(expected); return value
    }
    public func searchNew(keyword: String, useAlternativeHost: Bool = false) async throws -> JSONValue {
        var response = try await eapi(path: "/api/cloudsearch/pc", fields: ["s": keyword, "type": "1", "limit": "30", "offset": "0", "total": "true"], host: useAlternativeHost ? "https://interface3.music.163.com" : "https://interface.music.163.com")
        if var result = response["result"].objectValue, let songs = result["songs"]?.arrayValue {
            result["songs"] = .array(songs.map { song in
                guard var fields = song.objectValue else { return song }
                for (short, canonical) in [("ar", "artists"), ("al", "album"), ("dt", "duration"), ("alia", "alias")] {
                    if fields[canonical] == nil, let value = fields[short] { fields[canonical] = value }
                }
                return .object(fields)
            })
            response["result"] = .object(result)
        }
        return response
    }
    public func getDatum(songIDs: [String], bitrate: Int = 999000) async throws -> [String: JSONValue] {
        let value = try await weapi(path: "/weapi/song/enhance/player/url", fields: ["ids": "[" + songIDs.joined(separator: ",") + "]", "br": String(bitrate), "csrf_token": ""])
        guard value["code"].intValue == 200 else { return [:] }
        return Dictionary((value["data"].arrayValue ?? []).compactMap { item in item["id"].stringValue.map { ($0, item) } }, uniquingKeysWith: { _, latest in latest })
    }
    public func getSongs(songIDs: [String]) async throws -> [String: JSONValue] {
        guard !songIDs.isEmpty else { return [:] }
        let requests = try JSONValue.array(songIDs.map { ["id": .string($0)] }).jsonString()
        let value = try await weapi(path: "/weapi/v3/song/detail", fields: ["c": requests, "os": "pc", "csrf_token": ""])
        guard value["code"].intValue == 200 else { return [:] }
        return Dictionary((value["songs"].arrayValue ?? []).compactMap { item in item["id"].stringValue.map { ($0, item) } }, uniquingKeysWith: { _, latest in latest })
    }
    public func getAlbum(albumID: String) async throws -> JSONValue {
        try await weapi(path: "/weapi/v1/album/" + WebClient.path(albumID), fields: ["csrf_token": ""])
    }
    public func getPlaylist(playlistID: String) async throws -> JSONValue {
        try await weapi(path: "/weapi/v6/playlist/detail", fields: ["csrf_token": "", "id": playlistID, "offset": "0", "total": "true", "limit": "1000", "n": "1000"])
    }
    public func getLyric(songID: String) async throws -> JSONValue {
        try await weapi(path: "/weapi/song/lyric", fields: ["id": songID, "os": "pc", "lv": "-1", "kv": "-1", "tv": "-1", "rv": "-1", "csrf_token": ""])
    }
    public func getLyricNew(songID: String) async throws -> JSONValue {
        try await eapi(path: "/api/song/lyric/v1", fields: ["id": songID, "cp": "false", "lv": "0", "kv": "0", "tv": "0", "rv": "0", "yv": "0", "ytv": "0", "yrv": "0", "csrf_token": ""])
    }
    private var headers: [String: String] { ["Referer": "https://music.163.com/", "Cookie": cookie, "Content-Type": "application/x-www-form-urlencoded"] }
    private func weapi(path: String, fields: [String: String]) async throws -> JSONValue {
        let expected = generation
        let prepared = try NeteaseWire.prepareWEAPI(fields: fields, secretKey: secretKey)
        let value = try await client.json(WebClient.request("https://music.163.com" + path, query: ["csrf_token": ""], method: "POST", body: WebClient.form(prepared), headers: headers))
        try check(expected); return value
    }
    private func eapi(path: String, fields: [String: String], host: String = "https://interface3.music.163.com") async throws -> JSONValue {
        let expected = generation
        let milliseconds = Int64(now().timeIntervalSince1970 * 1000)
        let header = ["__csrf": "", "appver": "8.0.0", "buildver": String(milliseconds / 1000), "channel": "", "deviceId": "", "mobilename": "", "resolution": "1920x1080", "os": "android", "osver": "", "requestId": "\(milliseconds)_\(Int.random(in: 1000...9999))", "versioncode": "140", "MUSIC_U": ""]
        var fields = fields
        fields["header"] = try JSONValue.object(header.mapValues(JSONValue.string)).jsonString()
        let body = try NeteaseWire.prepareEAPI(path: path, fields: fields)
        let request = try WebClient.request(host + path.replacingOccurrences(of: "/api/", with: "/eapi/"), method: "POST", body: WebClient.form(body), headers: ["User-Agent": "Mozilla/5.0 (Linux; Android 9; PCT-AL10) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/70.0.3538.64 HuaweiBrowser/10.0.3.311 Mobile Safari/537.36", "Referer": "https://music.163.com/", "Content-Type": "application/x-www-form-urlencoded", "Cookie": header.keys.sorted().map { "\($0)=\(header[$0]!)" }.joined(separator: "; ")])
        let data = try await client.response(request).data
        try check(expected)
        if let plain = try? JSONValue.parse(data) { return plain }
        return try JSONValue.parse(LyricsCrypto.aes(data, key: Data("e82ckenh8dichen8".utf8), decrypt: true))
    }
    private func check(_ expected: Int) throws { try Task.checkCancellation(); guard expected == generation else { throw CancellationError() } }
}

/// Stateless protocol encoding, public for deterministic request-signature tests and custom transports.
public enum NeteaseWire {
    public static func prepareEAPI(path: String, fields: [String: String]) throws -> [String: String] {
        let text = try JSONValue.object(fields.mapValues(JSONValue.string)).jsonString()
        let digest = LyricsCrypto.md5(Data("nobody\(path)use\(text)md5forencrypt".utf8)).lowercased()
        let data = Data("\(path)-36cd479b6b5-\(text)-36cd479b6b5-\(digest)".utf8)
        let encrypted = try LyricsCrypto.aes(data, key: Data("e82ckenh8dichen8".utf8))
        return ["params": encrypted.map { String(format: "%02X", $0) }.joined()]
    }
    public static func prepareWEAPI(fields: [String: String], secretKey: String) throws -> [String: String] {
        guard secretKey.utf8.count == 16, secretKey.utf8.allSatisfy({ $0 < 128 }) else { throw WebAPIError.configuration("WEAPI secret must contain 16 ASCII bytes") }
        let text = try JSONValue.object(fields.mapValues(JSONValue.string)).encoded()
        let iv = Data("0102030405060708".utf8)
        let first = try LyricsCrypto.aes(text, key: Data("0CoJUm6Qyw8W8jud".utf8), iv: iv, ecb: false).base64EncodedString()
        let second = try LyricsCrypto.aes(Data(first.utf8), key: Data(secretKey.utf8), iv: iv, ecb: false).base64EncodedString()
        return ["params": second, "encSecKey": rsaSecret(secretKey)]
    }
    /// The protocol uses raw modular exponentiation (not PKCS#1 padding).
    public static func rsaSecret(_ secret: String) -> String {
        let modulus = limbs("e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b725152b3ab17a876aea8a5aa76d2e417629ec4ee341f56135fccf695280104e0312ecbda92557c93870114af6c9d05c4f7f0c3685b7a46bee255932575cce10b424d813cfe4875d3e82047b97ddef52741d546b8e289dc6935b3ece0462db0a22b8e7")
        var base = limbs(secret.utf8.reversed().map { String(format: "%02x", $0) }.joined())
        var result = [UInt32](repeating: 0, count: 33); result[0] = 1
        var exponent = 65537
        while exponent > 0 {
            if exponent & 1 == 1 { result = multiply(result, base, modulus: modulus) }
            exponent >>= 1
            if exponent > 0 { base = multiply(base, base, modulus: modulus) }
        }
        return result.prefix(32).reversed().map { String(format: "%08x", $0) }.joined()
    }
    private static func limbs(_ hex: String) -> [UInt32] {
        var result = [UInt32](repeating: 0, count: 33)
        var end = hex.endIndex, index = 0
        while end > hex.startIndex && index < result.count {
            let start = hex.index(end, offsetBy: -8, limitedBy: hex.startIndex) ?? hex.startIndex
            result[index] = UInt32(hex[start..<end], radix: 16) ?? 0
            end = start; index += 1
        }
        return result
    }
    private static func add(_ a: [UInt32], _ b: [UInt32], modulus: [UInt32]) -> [UInt32] {
        var result = a, carry: UInt64 = 0
        for index in result.indices {
            let sum = UInt64(a[index]) + UInt64(b[index]) + carry
            result[index] = UInt32(truncatingIfNeeded: sum); carry = sum >> 32
        }
        var comparison = 0
        for index in result.indices.reversed() where result[index] != modulus[index] {
            comparison = result[index] > modulus[index] ? 1 : -1; break
        }
        if comparison >= 0 {
            var borrow: UInt64 = 0
            for index in result.indices {
                let subtrahend = UInt64(modulus[index]) + borrow
                let current = UInt64(result[index])
                result[index] = UInt32(truncatingIfNeeded: current &- subtrahend)
                borrow = current < subtrahend ? 1 : 0
            }
        }
        return result
    }
    private static func multiply(_ a: [UInt32], _ b: [UInt32], modulus: [UInt32]) -> [UInt32] {
        var result = [UInt32](repeating: 0, count: 33), current = a
        for word in b.prefix(32) {
            for bit in 0..<32 {
                if word & (UInt32(1) << bit) != 0 { result = add(result, current, modulus: modulus) }
                current = add(current, current, modulus: modulus)
            }
        }
        return result
    }
}

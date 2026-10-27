import Foundation
import CryptoKit

public struct SpotifyTrackCandidate: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var artistName: String
    public var albumName: String
    public var durationMs: Int?
    public var raw: JSONValue
    public init(id: String, title: String, artistName: String, albumName: String, durationMs: Int? = nil, raw: JSONValue = .null) {
        self.id = id; self.title = title; self.artistName = artistName; self.albumName = albumName; self.durationMs = durationMs; self.raw = raw
    }
}

public actor SpotifyAPI {
    public typealias OAuthTokenProvider = @Sendable (_ rejectedToken: String?) async throws -> String
    private struct Token: Sendable { let value: String; let expiry: Date; let oauth: Bool }
    private let client: WebClient
    private let cookieClient: WebClient?
    private let now: @Sendable () -> Date
    private var spDc: String
    private var explicitToken: Token?
    private var webToken: Token?
    private var oauthProvider: OAuthTokenProvider?
    private var generation = 0
    private var webRefresh: (id: UUID, task: Task<Token, Error>)?
    private static let userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"
    private static let hashes = ["0dff51c99e552b992377a2a6f40d213dc42b62db86ca0bcf16cf3934aec1aae6", "75bbf6bfcfdf85b8fc828417bfad92b7cd66bf7f556d85670f4da8292373ebec"]
    private static let secretURLs = ["https://code.thetadev.de/ThetaDev/spotify-secrets/raw/branch/main/secrets/secretDict.json", "https://raw.githubusercontent.com/Thereallo1026/spotify-secrets/refs/heads/main/secrets/secretDict.json", "https://raw.githubusercontent.com/xyloflake/spot-secrets-go/main/secrets/secretDict.json"]
    private static let bundledSecret = #"{"59":[123,105,79,70,110,59,52,125,60,49,80,70,89,75,80,86,63,53,123,37,117,49,52,93,77,62,47,86,48,104,68,72],"60":[79,109,69,123,90,65,46,74,94,34,58,48,70,71,92,85,122,63,91,64,87,87],"61":[44,55,47,42,70,40,34,114,76,74,50,111,120,97,75,76,94,102,43,69,49,120,118,80,64,78]}"#
    public init(transport: any HTTPTransport = URLSessionTransport(), cookieTransport: (any HTTPTransport)? = nil, spDc: String? = nil, accessToken: String? = nil, expirationTimestampMs: Int64 = 0, oauthTokenProvider: OAuthTokenProvider? = nil, now: @escaping @Sendable () -> Date = { Date() }) {
        client = WebClient(transport: transport); self.cookieClient = cookieTransport.map { WebClient(transport: $0) }; self.now = now
        self.spDc = Self.normalizeSpDc(spDc); self.oauthProvider = oauthTokenProvider
        if let accessToken, !accessToken.isEmpty { explicitToken = Token(value: accessToken, expiry: expirationTimestampMs > 0 ? Date(timeIntervalSince1970: Double(expirationTimestampMs) / 1000) : .distantFuture, oauth: false) }
    }
    public func setSpDc(_ value: String?) { invalidate(); spDc = Self.normalizeSpDc(value); webToken = nil }
    public func getSpDc() -> String { spDc }
    public func setAccessToken(_ value: String?, expirationTimestampMs: Int64 = 0) {
        invalidate(); webToken = nil
        explicitToken = value.flatMap { $0.isEmpty ? nil : Token(value: $0, expiry: expirationTimestampMs > 0 ? Date(timeIntervalSince1970: Double(expirationTimestampMs) / 1000) : .distantFuture, oauth: false) }
    }
    public func setOAuthTokenProvider(_ provider: OAuthTokenProvider?) { invalidate(); oauthProvider = provider; webToken = nil }
    public func getAccessToken() -> String { webToken?.value ?? explicitToken?.value ?? "" }
    public func getAccessTokenExpirationTimestampMs() -> Int64 {
        guard let value = webToken ?? explicitToken, value.expiry != .distantFuture else { return 0 }
        return Int64(value.expiry.timeIntervalSince1970 * 1000)
    }
    /// App extension for the existing REST search path, preferring its externally managed OAuth.
    public func search(query: String, limit: Int = 10) async throws -> JSONValue {
        let data = try await authorized("https://api.spotify.com/v1/search", query: ["q": query, "type": "track", "limit": String(limit), "market": "from_token"], preferOAuth: true)
        return try JSONValue.parse(data)
    }
    public func searchTrackCandidates(song: String, artist: String, limit: Int = 10) async throws -> [SpotifyTrackCandidate] {
        let query = [song, artist].filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.joined(separator: " ")
        guard !query.isEmpty else { return [] }
        let expected = generation
        for hash in Self.hashes {
            let variables: JSONValue = ["searchTerm": .string(query), "offset": 0, "limit": .integer(Int64(limit)), "numberOfTopResults": .integer(Int64(min(5, limit)))]
            let extensions: JSONValue = ["persistedQuery": ["version": 1, "sha256Hash": .string(hash)]]
            do {
                let data = try await authorized("https://api-partner.spotify.com/pathfinder/v1/query", query: ["operationName": "searchDesktop", "variables": variables.jsonString(), "extensions": extensions.jsonString()]); try check(expected)
                // A successful HTTP response can still contain invalid JSON;
                // the reference treats it as no candidates and tries the next hash.
                if let parsed = try? JSONValue.parse(data) {
                    let result = Self.pathfinderCandidates(parsed)
                    if !result.isEmpty { return result }
                }
            } catch WebAPIError.httpStatus(let code) where code == 400 || code == 404 { try check(expected); continue }
        }
        let response = try await search(query: query, limit: limit); try check(expected)
        return (response["tracks"]["items"].arrayValue ?? []).compactMap { item in
            guard let id = item["id"].stringValue, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let title = item["name"].stringValue, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return SpotifyTrackCandidate(id: id, title: title, artistName: (item["artists"].arrayValue ?? []).compactMap { $0["name"].stringValue }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.joined(separator: ", "), albumName: item["album"]["name"].stringValue ?? "", durationMs: item["duration_ms"].intValue, raw: item)
        }
    }
    public func getLyrics(trackID: String) async throws -> String {
        let bytes = try await authorized("https://spclient.wg.spotify.com/color-lyrics/v2/track/" + WebClient.path(trackID), query: ["format": "json", "market": "from_token"])
        guard let raw = String(data: bytes, encoding: .utf8) else { throw WebAPIError.invalidResponse("Spotify UTF-8") }; return raw
    }
    private func invalidate() { generation += 1; webRefresh?.task.cancel(); webRefresh = nil }
    private func check(_ expected: Int) throws { try Task.checkCancellation(); guard expected == generation else { throw CancellationError() } }
    private func authorized(_ endpoint: String, query: [String: String], preferOAuth: Bool = false) async throws -> Data {
        let expected = generation
        var token = try await token(preferOAuth: preferOAuth); try check(expected)
        var refreshedOAuth = false, refreshedWeb = false
        while true {
            let request = try WebClient.request(endpoint, query: query, headers: ["Authorization": "Bearer \(token.value)", "User-Agent": Self.userAgent, "App-Platform": "WebPlayer", "Origin": "https://open.spotify.com", "Referer": "https://open.spotify.com/"])
            let response = try await client.response(request, validateStatus: false); try check(expected)
            if (200..<300).contains(response.statusCode) { return response.data }
            guard response.statusCode == 401 || response.statusCode == 403 else { throw WebAPIError.httpStatus(response.statusCode) }
            if response.statusCode == 401, token.oauth, !refreshedOAuth {
                refreshedOAuth = true; token = try await self.token(preferOAuth: true, rejected: token.value); try check(expected); continue
            }
            if !spDc.isEmpty, !refreshedWeb {
                refreshedWeb = true
                if webToken?.value == token.value { webToken = nil }
                token = try await self.token(forceWeb: true); try check(expected); continue
            }
            throw WebAPIError.httpStatus(response.statusCode)
        }
    }
    private func token(forceWeb: Bool = false, preferOAuth: Bool = false, rejected: String? = nil) async throws -> Token {
        let expected = generation
        if !forceWeb, !preferOAuth, let webToken, webToken.expiry.timeIntervalSince(now()) > 60 { return webToken }
        if !forceWeb, let provider = oauthProvider {
            do {
                let value = try await provider(rejected); try check(expected)
                guard !value.isEmpty else { throw WebAPIError.configuration("Spotify OAuth token is empty") }
                return Token(value: value, expiry: .distantFuture, oauth: true)
            } catch is CancellationError { throw CancellationError() }
            catch { try check(expected); if spDc.isEmpty { throw error } }
        }
        if !forceWeb, let explicitToken, explicitToken.expiry > now() { return explicitToken }
        if let webToken, webToken.expiry.timeIntervalSince(now()) > 60 { return webToken }
        guard !spDc.isEmpty else { throw WebAPIError.configuration("Spotify requires OAuth, an access token or sp_dc") }
        let refresh: (id: UUID, task: Task<Token, Error>)
        if let pending = webRefresh { refresh = pending }
        else { refresh = (UUID(), Task { try await self.refreshWebToken() }); webRefresh = refresh }
        do {
            let result = try await refresh.task.value; try check(expected)
            if webRefresh?.id == refresh.id { webToken = result; webRefresh = nil }
            return result
        } catch {
            if webRefresh?.id == refresh.id { webRefresh = nil }; try check(expected); throw error
        }
    }
    private func refreshWebToken() async throws -> Token {
        do { return try await exchangeToken(using: client) }
        catch WebAPIError.httpStatus(let status) where [401, 403].contains(status) {
            guard let cookieClient else { throw WebAPIError.httpStatus(status) }
            return try await exchangeToken(using: cookieClient)
        }
    }
    private func exchangeToken(using transport: WebClient) async throws -> Token {
        let expected = generation, cookie = spDc
        for legacy in [false, true] {
            let time = try await transport.json(WebClient.request("https://open.spotify.com/api/server-time")); try check(expected)
            guard let seconds = time["serverTime"].doubleValue, seconds.isFinite, seconds > 0, seconds < Double(Int64.max) else { throw WebAPIError.invalidResponse("Spotify server time") }
            let secret = try await latestSecret(); try check(expected)
            let otp = Self.generateTOTP(serverTimeSeconds: Int64(seconds), secret: secret.value)
            var parameters = ["reason": legacy ? "transport" : "init", "productType": "web-player", "totp": otp, "totpVer": secret.version, "totpServer": otp]
            if legacy { parameters["ts"] = String(Int64(now().timeIntervalSince1970)) }
            let response = try await transport.response(WebClient.request("https://open.spotify.com/api/token", query: parameters, headers: ["User-Agent": Self.userAgent, "App-Platform": "WebPlayer", "Origin": "https://open.spotify.com", "Referer": "https://open.spotify.com/", "Cookie": "sp_dc=\(cookie)"]), validateStatus: false); try check(expected)
            if response.statusCode == 400 && !legacy { continue }
            guard (200..<300).contains(response.statusCode) else { throw WebAPIError.httpStatus(response.statusCode) }
            let json = try JSONValue.parse(response.data)
            guard let token = json["accessToken"].stringValue, !token.isEmpty, json["isAnonymous"].boolValue != true else { throw WebAPIError.httpStatus(401) }
            guard let milliseconds = json["accessTokenExpirationTimestampMs"].doubleValue, milliseconds.isFinite else { throw WebAPIError.invalidResponse("Spotify token expiry") }
            return Token(value: token, expiry: Date(timeIntervalSince1970: milliseconds / 1000), oauth: false)
        }
        throw WebAPIError.httpStatus(400)
    }
    private func latestSecret() async throws -> (value: String, version: String) {
        let expected = generation
        for endpoint in Self.secretURLs {
            do {
                let response = try await client.json(WebClient.request(endpoint)); try check(expected)
                if let secret = Self.parseSecret(response) { return secret }
            } catch is CancellationError { throw CancellationError() }
            catch { try check(expected); continue }
        }
        guard let secret = Self.parseSecret(try JSONValue.parse(Data(Self.bundledSecret.utf8))) else { throw WebAPIError.invalidResponse("Spotify token protocol") }
        return secret
    }
    private static func parseSecret(_ json: JSONValue) -> (value: String, version: String)? {
        guard let version = json.objectValue?.keys.compactMap(Int.init).max(), let array = json[String(version)].arrayValue, !array.isEmpty else { return nil }
        let bytes = array.compactMap(\.intValue)
        guard bytes.count == array.count else { return nil }
        return (bytes.enumerated().map { String($0.element ^ (($0.offset % 33) + 9)) }.joined(), String(version))
    }
    public nonisolated static func generateTOTP(serverTimeSeconds: Int64, secret: String) -> String {
        var counter = (serverTimeSeconds / 30).bigEndian
        let data = withUnsafeBytes(of: &counter) { Data($0) }
        let mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: data, using: SymmetricKey(data: Data(secret.utf8))))
        let offset = Int(mac[mac.count - 1] & 0x0f)
        let binary = (UInt32(mac[offset] & 0x7f) << 24) | (UInt32(mac[offset + 1]) << 16) | (UInt32(mac[offset + 2]) << 8) | UInt32(mac[offset + 3])
        return String(format: "%06u", binary % 1_000_000)
    }
    private static func normalizeSpDc(_ value: String?) -> String {
        let value = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let part = value.components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.lowercased().hasPrefix("sp_dc=") }
        return (part.map { String($0.dropFirst(6)) } ?? value).trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }
    private static func pathfinderCandidates(_ response: JSONValue) -> [SpotifyTrackCandidate] {
        for key in ["searchV2", "search"] {
            let results = (response["data"][key]["tracks"]["items"].arrayValue ?? []).compactMap { raw -> SpotifyTrackCandidate? in
                let data = raw["data"].isNull ? raw : raw["data"]
                let uri = data["uri"].stringValue ?? ""
                let id = data["id"].stringValue ?? (uri.hasPrefix("spotify:track:") ? String(uri.dropFirst(14)) : "")
                let title = data["name"].stringValue ?? data["track"]["name"].stringValue ?? ""
                guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                let artists = data["artists"]["items"].arrayValue ?? data["track"]["artists"]["items"].arrayValue ?? []
                let artist = artists.compactMap { item in item["profile"]["name"].stringValue ?? item["data"]["name"].stringValue ?? item["data"]["profile"]["name"].stringValue ?? item["name"].stringValue }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.joined(separator: ", ")
                return SpotifyTrackCandidate(id: id, title: title, artistName: artist, albumName: data["albumOfTrack"]["name"].stringValue ?? data["album"]["name"].stringValue ?? "", durationMs: data["duration"]["totalMilliseconds"].intValue ?? data["duration_ms"].intValue, raw: raw)
            }
            if !results.isEmpty { return results }
        }
        return []
    }
}

import Foundation

public actor AppleMusicAPI {
    /// The App opts into strict account resolution; the library's default retains the upstream US fallback.
    public enum StorefrontPolicy: Sendable { case upstreamFallback, requireAuthenticated }
    public enum AuthorizationRetryPolicy: Sendable { case upstream, unauthorizedOrForbidden }
    private struct Token: Sendable { var value: String; var expiry: Date }
    private struct Region: Sendable { var storefront: String; var language: String }
    private let client: WebClient
    private let now: @Sendable () -> Date
    private let storefrontPolicy: StorefrontPolicy
    private let authorizationRetryPolicy: AuthorizationRetryPolicy
    private var mediaUserToken: String?
    private var accessToken: Token?
    private var region: Region?
    private var generation = 0
    private var tokenRefresh: (id: UUID, task: Task<Token, Error>)?
    private var regionRefresh: (id: UUID, task: Task<Region, Error>)?
    public init(transport: any HTTPTransport = URLSessionTransport(), mediaUserToken: String? = nil, accessToken: String? = nil, storefrontPolicy: StorefrontPolicy = .upstreamFallback, authorizationRetryPolicy: AuthorizationRetryPolicy = .upstream, now: @escaping @Sendable () -> Date = { Date() }) {
        client = WebClient(transport: transport); self.mediaUserToken = mediaUserToken
        self.storefrontPolicy = storefrontPolicy; self.authorizationRetryPolicy = authorizationRetryPolicy; self.now = now
        if let accessToken { self.accessToken = Token(value: accessToken, expiry: Self.expiry(accessToken)) }
    }
    public func setMediaUserToken(_ value: String?) {
        let normalized = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized != mediaUserToken else { return }
        invalidate(); mediaUserToken = normalized; region = nil
    }
    public func setAccessToken(_ value: String?) {
        invalidate(); accessToken = value.map { Token(value: $0.trimmingCharacters(in: .whitespacesAndNewlines), expiry: Self.expiry($0)) }
    }
    public func getAccessToken() -> String { accessToken?.value ?? "" }
    public func setStorefrontCache(_ storefront: String, language: String? = nil, mediaUserToken: String? = nil) throws {
        guard storefront.count == 2, storefront.utf8.allSatisfy({ (97...122).contains($0) }) else { throw WebAPIError.configuration("Invalid Apple storefront") }
        invalidate()
        if let mediaUserToken { self.mediaUserToken = mediaUserToken }
        region = Region(storefront: storefront, language: language?.isEmpty == false ? language! : "en-US")
    }
    public func getStorefront() -> String { region?.storefront ?? "us" }
    public func getLanguage() -> String { region?.language ?? "en-US" }
    public func resolveStorefront() async throws -> String { try await resolveRegion().storefront }
    public func search(keyword: String, limit: Int = 20, locale: String? = nil) async throws -> JSONValue {
        let expected = generation, resolved = try await resolveRegion(); try check(expected)
        return try await authorized("https://amp-api.music.apple.com/v1/catalog/\(resolved.storefront)/search", query: ["term": keyword, "types": "songs", "limit": String(limit), "l": locale ?? resolved.language], locale: locale ?? resolved.language)
    }
    /// The complete response remains available, including lyrics and syllable-lyrics relationships.
    public func getLyricsContainer(songID: String, locale: String = "zh-hans-cn") async throws -> JSONValue {
        let expected = generation, resolved = try await resolveRegion(); try check(expected)
        return try await authorized("https://amp-api.music.apple.com/v1/catalog/\(resolved.storefront)/songs/\(WebClient.path(songID))", query: ["include[songs]": "syllable-lyrics", "extend": "ttmlLocalizations", "l": locale], locale: locale)
    }
    /// Adds the convenience ttml field without deleting the unmodified response container.
    public func getLyrics(songID: String, locale: String = "zh-hans-cn") async throws -> JSONValue {
        var result = try await getLyricsContainer(songID: songID, locale: locale)
        if let ttml = Self.rawTTML(in: result), ttml.contains("begin="), ttml.contains("end=") { result["ttml"] = .string(ttml) }
        return result
    }
    public func getTTML(songID: String, locale: String = "zh-hans-cn") async throws -> String? { Self.rawTTML(in: try await getLyricsContainer(songID: songID, locale: locale)) }
    public nonisolated static func rawTTML(in response: JSONValue) -> String? {
        for song in response["data"].arrayValue ?? [] {
            for relation in ["syllable-lyrics", "lyrics"] {
                for item in song["relationships"][relation]["data"].arrayValue ?? [] {
                    let attributes = item["attributes"]
                    for key in ["ttmlLocalizations", "ttml"] {
                        if case .string(let raw) = attributes[key], !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return raw }
                    }
                }
            }
        }
        if case .string(let raw) = response["ttml"], !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return raw }
        return nil
    }
    private func invalidate() {
        generation += 1
        tokenRefresh?.task.cancel(); tokenRefresh = nil
        regionRefresh?.task.cancel(); regionRefresh = nil
    }
    private func check(_ expected: Int) throws { try Task.checkCancellation(); guard expected == generation else { throw CancellationError() } }
    private func resolveRegion() async throws -> Region {
        if let region { return region }
        if mediaUserToken?.isEmpty != false {
            guard storefrontPolicy == .upstreamFallback else { throw WebAPIError.configuration("Apple Music User Token is required") }
            return Region(storefront: "us", language: "en-US")
        }
        let expected = generation
        let refresh: (id: UUID, task: Task<Region, Error>)
        if let pending = regionRefresh { refresh = pending }
        else { refresh = (UUID(), Task { try await self.fetchRegion() }); regionRefresh = refresh }
        do {
            let result = try await refresh.task.value; try check(expected)
            if regionRefresh?.id == refresh.id { region = result; regionRefresh = nil }
            return result
        } catch {
            if regionRefresh?.id == refresh.id { regionRefresh = nil }
            try check(expected)
            if error is CancellationError { throw error }
            if storefrontPolicy == .upstreamFallback { let fallback = Region(storefront: "us", language: "en-US"); region = fallback; return fallback }
            throw error
        }
    }
    private func fetchRegion() async throws -> Region {
        let json = try await authorized("https://amp-api.music.apple.com/v1/me/storefront", query: [:], locale: "en-US")
        guard let items = json["data"].arrayValue, let item = items.first,
              storefrontPolicy != .requireAuthenticated || (items.count == 1 && item["type"].stringValue == "storefronts"),
              case .string(let id) = item["id"],
              id.utf8.count == 2, id.utf8.allSatisfy({ (97...122).contains($0) }) else { throw WebAPIError.invalidResponse("Apple storefront") }
        return Region(storefront: id, language: item["attributes"]["defaultLanguageTag"].stringValue ?? "en-US")
    }
    private func authorized(_ endpoint: String, query: [String: String], locale: String) async throws -> JSONValue {
        let expected = generation
        var token = try await token(); try check(expected)
        for attempt in 0...1 {
            var headers = ["Authorization": "Bearer \(token.value)", "Origin": "https://music.apple.com", "Referer": "https://music.apple.com/", "Accept-Language": "\(locale),en;q=0.9"]
            if let mediaUserToken, !mediaUserToken.isEmpty { headers["media-user-token"] = mediaUserToken }
            let response = try await client.response(WebClient.request(endpoint, query: query, headers: headers), validateStatus: false)
            try check(expected)
            if (200..<300).contains(response.statusCode) { return try JSONValue.parse(response.data) }
            let tokenRejected = response.statusCode == 401 || (response.statusCode == 403 && (authorizationRetryPolicy == .unauthorizedOrForbidden || (response.data.isEmpty && response.header("Content-Type")?.hasPrefix("application/octet-stream") == true)))
            if attempt == 0, tokenRejected { token = try await self.token(rejected: token.value); try check(expected); continue }
            throw WebAPIError.httpStatus(response.statusCode)
        }
        throw WebAPIError.httpStatus(401)
    }
    private func token(rejected: String? = nil) async throws -> Token {
        if let rejected, accessToken?.value == rejected { accessToken = nil }
        if let accessToken, accessToken.expiry.timeIntervalSince(now()) > 60 { return accessToken }
        let expected = generation
        let refresh: (id: UUID, task: Task<Token, Error>)
        if let pending = tokenRefresh { refresh = pending }
        else { refresh = (UUID(), Task { try await self.fetchToken() }); tokenRefresh = refresh }
        do {
            let result = try await refresh.task.value; try check(expected)
            if tokenRefresh?.id == refresh.id { accessToken = result; tokenRefresh = nil }
            return result
        } catch {
            if tokenRefresh?.id == refresh.id { tokenRefresh = nil }; try check(expected); throw error
        }
    }
    private func fetchToken() async throws -> Token {
        let expected = generation
        let html = try await client.string(WebClient.request("https://music.apple.com/us/browse")); try check(expected)
        let assets = try NSRegularExpression(pattern: #"(?:https://music\.apple\.com)?/?assets/index[^\"'<>\s]*?\.js"#, options: .caseInsensitive)
        let matches = assets.matches(in: html, range: NSRange(location: 0, length: html.utf16.count))
        var paths = matches.map { (html as NSString).substring(with: $0.range) }
        if paths.contains(where: { !$0.contains("index-legacy") }) { paths.removeAll { $0.contains("index-legacy") } }
        let expression = try NSRegularExpression(pattern: #"eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+"#)
        var visited = Set<String>()
        for path in paths.prefix(20) where visited.insert(path).inserted {
            guard let url = URL(string: path, relativeTo: URL(string: "https://music.apple.com/"))?.absoluteURL, url.scheme == "https", url.host == "music.apple.com" else { continue }
            let script = try await client.string(WebClient.request(url.absoluteString)); try check(expected)
            var candidates: [(Token, Int)] = []
            for match in expression.matches(in: script, range: NSRange(location: 0, length: script.utf16.count)) {
                let text = (script as NSString).substring(with: match.range), parts = text.split(separator: ".")
                guard parts.count == 3, let header = Self.jwtPart(parts[0]), let payload = Self.jwtPart(parts[1]), let exp = payload["exp"].doubleValue else { continue }
                let expiry = Date(timeIntervalSince1970: exp)
                guard expiry.timeIntervalSince(now()) > 60 else { continue }
                let score = (header["kid"].stringValue?.lowercased() == "webplaykid" ? 100 : 0) + (payload["iss"].stringValue?.lowercased() == "ampwebplay" ? 100 : 0) + (payload.contains("root_https_origin") ? 10 : 0)
                candidates.append((Token(value: text, expiry: expiry), score))
            }
            if let best = candidates.max(by: { $0.1 < $1.1 }) { return best.0 }
        }
        throw WebAPIError.invalidResponse("Apple access token")
    }
    private static func jwtPart(_ part: Substring) -> JSONValue? {
        var text = String(part).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        guard let data = Data(base64Encoded: text) else { return nil }; return try? JSONValue.parse(data)
    }
    private static func expiry(_ value: String) -> Date {
        let parts = value.split(separator: ".")
        guard parts.count >= 2, let payload = jwtPart(parts[1]), let exp = payload["exp"].doubleValue else { return .distantPast }
        return Date(timeIntervalSince1970: exp)
    }
}

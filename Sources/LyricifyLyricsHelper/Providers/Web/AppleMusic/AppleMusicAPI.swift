import Foundation

public actor AppleMusicAPI {
    private struct Token: Sendable { var value: String; var expiry: Date }
    private struct Region: Sendable { var storefront: String; var language: String }
    private let client: WebClient
    private let now: @Sendable () -> Date
    private var mediaUserToken: String?
    private var accessToken: Token?
    private let usesSuppliedCredentials: Bool
    private var region: Region?
    private var generation = 0
    private var tokenRefresh: (id: UUID, task: Task<Token, Error>)?
    private var regionRefresh: (id: UUID, task: Task<Region, Error>)?
    public init(transport: any HTTPTransport = URLSessionTransport(), mediaUserToken: String? = nil, accessToken: String? = nil, now: @escaping @Sendable () -> Date = { Date() }) {
        client = WebClient(transport: transport); self.mediaUserToken = mediaUserToken
        self.usesSuppliedCredentials = false
        self.now = now
        if let accessToken { self.accessToken = Token(value: accessToken, expiry: Self.expiry(accessToken)) }
    }
    /// The caller owns renewal of this credential pair. Account discovery is strict:
    /// a failed storefront lookup propagates to the caller.
    public init(transport: any HTTPTransport, authenticatedWith bearer: String, mediaUserToken: String) {
        client = WebClient(transport: transport)
        usesSuppliedCredentials = true
        now = { Date() }
        self.mediaUserToken = mediaUserToken
        accessToken = Token(value: bearer, expiry: .distantFuture)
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
    /// Resolves the public web bearer without making an account request.
    public func resolvedAccessToken(rejecting rejected: String? = nil) async throws -> String {
        try await token(rejected: rejected).value
    }
    public func discardAccessToken(ifMatching value: String) {
        if accessToken?.value == value { accessToken = nil }
    }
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
        try await getLyricsContainer(songID: songID, locale: locale, pronunciationScript: nil)
    }
    /// Requests a source pronunciation track using Apple's script parameter.
    public func getLyricsContainer(songID: String, locale: String, pronunciationScript: String?) async throws -> JSONValue {
        let expected = generation, resolved = try await resolveRegion(); try check(expected)
        var query = ["include[songs]": "syllable-lyrics", "extend": "ttmlLocalizations", "l": locale]
        query["l[script]"] = pronunciationScript
        return try await authorized("https://amp-api.music.apple.com/v1/catalog/\(resolved.storefront)/songs/\(WebClient.path(songID))", query: query, locale: locale)
    }
    /// Mirrors C# LyricResponse.NormalizeTtml. The complete source response is
    /// available separately through getLyricsContainer.
    public func getLyrics(songID: String, locale: String = "zh-hans-cn") async throws -> JSONValue {
        var result = try await getLyricsContainer(songID: songID, locale: locale)
        result["ttml"] = Self.rawTTML(in: result).map(JSONValue.string) ?? .null
        return result
    }
    public func getTTML(songID: String, locale: String = "zh-hans-cn") async throws -> String? { Self.rawTTML(in: try await getLyricsContainer(songID: songID, locale: locale)) }
    /// C# LyricResponse.NormalizeTtml selects only the first song and first
    /// syllable-lyrics record. A nonempty localization is authoritative even
    /// when it has no timeline; another field or record is not a fallback.
    public nonisolated static func rawTTML(in response: JSONValue) -> String? {
        let attributes = response["data"][0]["relationships"]["syllable-lyrics"]["data"][0]["attributes"]
        let localized: String?
        if case .string(let value) = attributes["ttmlLocalizations"], !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { localized = value }
        else { localized = nil }
        let selected: String?
        if let localized { selected = localized }
        else if case .string(let value) = attributes["ttml"] { selected = value }
        else { selected = nil }
        guard let selected, !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              selected.contains("begin="), selected.contains("end=") else { return nil }
        return selected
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
            if usesSuppliedCredentials { throw WebAPIError.configuration("Apple Music User Token is required") }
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
            if usesSuppliedCredentials || error is CancellationError { throw error }
            let fallback = Region(storefront: "us", language: "en-US"); region = fallback; return fallback
        }
    }
    private func fetchRegion() async throws -> Region {
        let json = try await authorized("https://amp-api.music.apple.com/v1/me/storefront", query: [:], locale: "en-US")
        guard let items = json["data"].arrayValue, let item = items.first,
              (!usesSuppliedCredentials || (items.count == 1 && item["type"].stringValue == "storefronts")),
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
            let tokenRejected = response.statusCode == 401 || (response.statusCode == 403 && (response.data.isEmpty && response.header("Content-Type")?.hasPrefix("application/octet-stream") == true))
            if !usesSuppliedCredentials, attempt == 0, tokenRejected { token = try await self.token(rejected: token.value); try check(expected); continue }
            throw WebAPIError.httpStatus(response.statusCode)
        }
        throw WebAPIError.httpStatus(401)
    }
    private func token(rejected: String? = nil) async throws -> Token {
        if let rejected, accessToken?.value == rejected { accessToken = nil }
        if usesSuppliedCredentials {
            guard let accessToken, !accessToken.value.isEmpty else { throw WebAPIError.configuration("Apple Music access token is required") }
            return accessToken
        }
        if let accessToken, accessToken.expiry.timeIntervalSince(now()) > 60 { return accessToken }
        let expected = generation
        let refresh: (id: UUID, task: Task<Token, Error>)
        if let pending = tokenRefresh { refresh = pending }
        else { refresh = (UUID(), Task { try await self.fetchToken() }); tokenRefresh = refresh }
        do {
            let result = try await refresh.task.value
            if tokenRefresh?.id == refresh.id { accessToken = result; tokenRefresh = nil }
            try check(expected)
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

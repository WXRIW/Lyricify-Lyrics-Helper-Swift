import Foundation

public struct MusixmatchOptions: Sendable {
    public enum RequestRetryPolicy: Sendable { case upstream, tokenRenewalOnly }
    public var apiBaseURL = "https://apic.musixmatch.com/ws/1.1/"
    public var appID = "android-player-v1.0"
    public var userAgent: String? = "Dalvik/2.1.0 (Linux; U; Android 13)"
    public var cookie: String? = "AWSELB=0; AWSELBCORS=0"
    public var timeout: TimeInterval = 4
    public var requestIDFactory: @Sendable () -> String = { UUID().uuidString.replacingOccurrences(of: "-", with: "") }
    public var configureRequest: (@Sendable (inout URLRequest) -> Void)?
    public var sendAsync: (@Sendable (URLRequest) async throws -> HTTPResponse)?
    public var minimumRequestInterval: TimeInterval = 0.25
    public var requestRetryCount = 5
    public var requestRetryPolicy: RequestRetryPolicy = .upstream
    public var resultRetryCount = 5
    public var sleep: @Sendable (TimeInterval) async throws -> Void = { seconds in
        if seconds > 0 { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
    }
    public init() {}
    public mutating func useAndroid() { self = MusixmatchOptions() }
    public mutating func useMobile() { useAndroid() }
    public mutating func useDesktop() {
        self = MusixmatchOptions()
        apiBaseURL = "https://apic-desktop.musixmatch.com/ws/1.1/"; appID = "web-desktop-app-v1.0"
        userAgent = WebClient.userAgent; requestIDFactory = { String(Int64(Date().timeIntervalSince1970 * 1000)) }
    }
}

public actor MusixmatchAPI {
    private let options: MusixmatchOptions
    private let client: WebClient
    private var userToken: String?
    private var generation = 0
    private var tokenRefresh: (id: UUID, task: Task<String, Error>)?
    public init(transport: any HTTPTransport = URLSessionTransport(), options: MusixmatchOptions = MusixmatchOptions()) {
        self.options = options
        let underlying: any HTTPTransport = options.sendAsync.map { ClosureHTTPTransport(send: $0) } ?? transport
        client = WebClient(transport: MusixmatchSerialTransport(underlying: underlying, interval: options.minimumRequestInterval, sleep: options.sleep))
    }
    public func setUserToken(_ value: String?) {
        generation += 1; tokenRefresh?.task.cancel(); tokenRefresh = nil
        userToken = Self.usable(value) ? value : nil
    }
    public func getUserToken() -> String? { userToken }
    public func getToken() async throws -> JSONValue { try await requestToken() }
    /// A single unfiltered search response for hosts that own candidate ranking.
    public func searchTracksResponse(keyword: String, pageSize: Int = 20) async throws -> JSONValue {
        guard (1...100).contains(pageSize) else { throw WebAPIError.configuration("Invalid Musixmatch page size") }
        return try await apiRequest("track.search", parameters: ["q": keyword, "page_size": String(pageSize), "page": "1", "s_track_rating": "desc"])
    }
    /// Returns the complete source container without requiring matcher metadata.
    public func getLyricsResponse(trackID: String) async throws -> JSONValue { try await lyricsResponse(trackID: trackID) }
    /// Duration is seconds, matching the upstream Web API (Searcher accepts milliseconds).
    public func getTrack(track: String, artist: String, duration: Int? = nil) async throws -> JSONValue? {
        guard let item = try await searchTracks(keyword: nil, track: track, artist: artist, duration: duration).first else { return nil }
        return ["message": ["header": ["status_code": 200, "confidence": 1000], "body": ["track": item]]]
    }
    public func searchTracks(keyword: String? = nil, track: String? = nil, artist: String? = nil, duration: Int? = nil) async throws -> [JSONValue] {
        let expected = generation
        var parameters = ["page_size": "10", "page": "1", "s_track_rating": "desc"]
        for (key, value) in [("q", keyword), ("q_track", track), ("q_artist", artist)] { if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parameters[key] = value } }
        if let duration, duration > 0 { parameters["q_duration"] = String(duration) }
        try validateOptions()
        for attempt in 0..<options.resultRetryCount {
            let response = try await apiRequest("track.search", parameters: parameters); try check(expected)
            let tracks = (response["message"]["body"]["track_list"].arrayValue ?? []).map { $0["track"] }.filter { !$0.isNull }
            if !tracks.isEmpty, Self.hasRelatedResult(tracks, keyword: keyword, title: track, artist: artist) { return tracks }
            if attempt + 1 < options.resultRetryCount { try await options.sleep(min(0.2 * Double(attempt + 1), 0.8)); try check(expected) }
        }
        return []
    }
    public func resolveTrack(identifier: String) async throws -> JSONValue? {
        let expected = generation
        if let id = Int32(identifier) {
            let value = try await apiRequest("track.get", parameters: ["track_id": String(id)]); try check(expected)
            let track = value["message"]["body"]["track"]
            if track["track_id"].intValue == Int(id) { return track }
            let matched = Self.matchedTrack(try await lyricsResponse(trackID: String(id))); try check(expected)
            return matched["track_id"].intValue == Int(id) ? matched : nil
        }
        let vanity = Self.normalizeVanity(identifier), parts = Self.normalizeVanity(identifier).split(separator: "/", maxSplits: 1)
        guard parts.count == 2 else { return nil }
        let artist = String(parts[0]).replacingOccurrences(of: "-", with: " "), title = String(parts[1]).replacingOccurrences(of: "-", with: " ")
        let tracks = try await searchTracks(track: title, artist: artist); try check(expected)
        return tracks.first { Self.normalizeVanity($0["commontrack_vanity_id"].stringValue ?? "").caseInsensitiveCompare(vanity) == .orderedSame }
            ?? tracks.first { item in
                guard item["track_name"].stringValue?.caseInsensitiveCompare(title) == .orderedSame else { return false }
                let names = (item["artist_name"].stringValue ?? "").replacingOccurrences(of: " feat. ", with: " & ").components(separatedBy: " & ")
                return names.contains { $0.caseInsensitiveCompare(artist) == .orderedSame }
            }
    }
    public func getFullLyrics(track: String, artist: String, duration: Int? = nil) async throws -> JSONValue? {
        guard let raw = try await getFullLyricsRaw(track: track, artist: artist, duration: duration) else { return nil }; return try JSONValue.parse(Data(raw.utf8))
    }
    public func getFullLyricsRaw(trackID: String, expectedVanityID: String? = nil) async throws -> String? {
        guard let id = Int32(trackID) else { return nil }
        let expected = generation
        try validateOptions()
        for attempt in 0..<options.resultRetryCount {
            let value = try await lyricsResponse(trackID: String(id)); try check(expected)
            let matched = Self.matchedTrack(value)
            let hasExpectedVanity = expectedVanityID.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false
            if matched["track_id"].intValue == Int(id), !hasExpectedVanity || Self.normalizeVanity(matched["commontrack_vanity_id"].stringValue ?? "").caseInsensitiveCompare(Self.normalizeVanity(expectedVanityID ?? "")) == .orderedSame { return try value.jsonString() }
            if attempt + 1 < options.resultRetryCount { try await options.sleep(min(0.2 * Double(attempt + 1), 0.8)); try check(expected) }
        }
        return nil
    }
    public func getFullLyricsRaw(track: String, artist: String, duration: Int? = nil) async throws -> String? {
        let expected = generation
        guard let result = try await searchTracks(track: track, artist: artist, duration: duration).first,
              let id = result["track_id"].stringValue else { return nil }
        try check(expected)
        return try await getFullLyricsRaw(trackID: id, expectedVanityID: result["commontrack_vanity_id"].stringValue)
    }
    public func getTranslations(trackID: String, language: String = "zh") async throws -> JSONValue {
        try await apiRequest("crowd.track.translations.get", parameters: ["translation_fields_set": "minimal", "selected_language": language, "track_id": trackID, "comment_format": "text", "part": "user"])
    }
    public func getTranslationsRaw(trackID: String, language: String = "zh") async throws -> String { try await getTranslations(trackID: trackID, language: language).jsonString() }
    private func lyricsResponse(trackID: String) async throws -> JSONValue {
        try await apiRequest("macro.subtitles.get", parameters: ["namespace": "lyrics_richsynched", "optional_calls": "track.richsync", "subtitle_format": "lrc", "track_id": trackID, "f_subtitle_length_max_deviation": "40"])
    }
    private func apiRequest(_ method: String, parameters: [String: String]) async throws -> JSONValue {
        try validateOptions()
        let expected = generation
        var lastError: Error = WebAPIError.invalidResponse("Musixmatch")
        for attempt in 0..<options.requestRetryCount {
            try check(expected)
            do {
                let token = try await ensureToken(); try check(expected)
                var parameters = parameters; parameters["usertoken"] = token; parameters["format"] = "json"
                let response = try await send(method, parameters: parameters); try check(expected)
                let value = try JSONValue.parse(response.data), header = value["message"]["header"]
                let status = header["status_code"].intValue ?? -1, hint = header["hint"].stringValue
                if status == 404 { return value }
                guard (200..<300).contains(response.statusCode) else { throw WebAPIError.httpStatus(response.statusCode) }
                if status == 200 { return value }
                if status == 401, hint?.lowercased() == "captcha" { throw WebAPIError.captcha }
                if status == 401, hint?.lowercased() == "renew", userToken == token { userToken = nil }
                throw WebAPIError.serviceStatus(status, hint)
            } catch is CancellationError { throw CancellationError() }
            catch WebAPIError.captcha { throw WebAPIError.captcha }
            catch {
                try check(expected)
                if options.requestRetryPolicy == .tokenRenewalOnly {
                    guard case WebAPIError.serviceStatus(401, let hint) = error, hint?.lowercased() == "renew" else { throw error }
                }
                lastError = error
            }
            if attempt + 1 < options.requestRetryCount { try await options.sleep(min(0.5 * pow(2, Double(attempt)), 2)); try check(expected) }
        }
        throw lastError
    }
    private func ensureToken() async throws -> String {
        if let userToken, Self.usable(userToken) { return userToken }
        let expected = generation
        let refresh: (id: UUID, task: Task<String, Error>)
        if let pending = tokenRefresh { refresh = pending }
        else {
            refresh = (UUID(), Task {
                let response = try await self.requestToken()
                guard let value = response["message"]["body"]["user_token"].stringValue, Self.usable(value) else { throw WebAPIError.invalidResponse("Musixmatch token") }
                return value
            }); tokenRefresh = refresh
        }
        do {
            let token = try await refresh.task.value; try check(expected)
            if tokenRefresh?.id == refresh.id { userToken = token; tokenRefresh = nil }
            return token
        } catch {
            if tokenRefresh?.id == refresh.id { tokenRefresh = nil }; try check(expected); throw error
        }
    }
    private func requestToken() async throws -> JSONValue {
        let expected = generation
        let response = try await send("token.get", parameters: ["user_language": "en"]); try check(expected)
        guard (200..<300).contains(response.statusCode) else { throw WebAPIError.httpStatus(response.statusCode) }
        let json = try JSONValue.parse(response.data), header = json["message"]["header"]
        let status = header["status_code"].intValue ?? -1, hint = header["hint"].stringValue
        if status == 401, hint?.lowercased() == "captcha" { throw WebAPIError.captcha }
        guard status == 200 else { throw WebAPIError.serviceStatus(status, hint) }
        return json
    }
    private func send(_ method: String, parameters: [String: String]) async throws -> HTTPResponse {
        try validateOptions()
        var parameters = parameters; parameters["app_id"] = options.appID; parameters["t"] = options.requestIDFactory()
        var headers: [String: String] = [:]
        if let userAgent = options.userAgent { headers["User-Agent"] = userAgent }
        if let cookie = options.cookie { headers["Cookie"] = cookie }
        let base = options.apiBaseURL.hasSuffix("/") ? options.apiBaseURL : options.apiBaseURL + "/"
        var request = try WebClient.request(base + method, query: parameters, headers: headers, timeout: options.timeout)
        options.configureRequest?(&request)
        return try await client.response(request, validateStatus: false)
    }
    private func validateOptions() throws {
        guard !options.apiBaseURL.isEmpty, !options.appID.isEmpty, options.timeout.isFinite, options.timeout > 0,
              options.requestRetryCount > 0, options.requestRetryCount <= 10, options.resultRetryCount > 0, options.resultRetryCount <= 10,
              options.minimumRequestInterval.isFinite, options.minimumRequestInterval >= 0 else { throw WebAPIError.configuration("Invalid Musixmatch options") }
    }
    private func check(_ expected: Int) throws { try Task.checkCancellation(); guard expected == generation else { throw CancellationError() } }
    private static func usable(_ value: String?) -> Bool { guard let value else { return false }; return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && value != "null" && value.contains { $0 != "0" } }
    private static func matchedTrack(_ response: JSONValue) -> JSONValue { response["message"]["body"]["macro_calls"]["matcher.track.get"]["message"]["body"]["track"] }
    private static func normalizeVanity(_ value: String) -> String { (value.removingPercentEncoding ?? value).trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
    private static func tokens(_ value: String?) -> [String] { (value ?? "").lowercased().components(separatedBy: CharacterSet(charactersIn: " -_/, .()[]&")).filter { $0.utf16.count > 1 } }
    private static func hasRelatedResult(_ results: [JSONValue], keyword: String?, title: String?, artist: String?) -> Bool {
        let keywords = tokens(keyword), titles = tokens(title), artists = tokens(artist)
        return results.contains { result in
            let actualTitle = (result["track_name"].stringValue ?? "").lowercased(), actualArtist = (result["artist_name"].stringValue ?? "").lowercased()
            if !titles.allSatisfy(actualTitle.contains) { return false }
            if !artists.isEmpty && !artists.contains(where: actualArtist.contains) { return false }
            if keywords.isEmpty { return true }
            let actual = actualTitle + " " + actualArtist
            return keywords.filter(actual.contains).count >= max(1, Int(ceil(Double(keywords.count) * 0.6)))
        }
    }
}

private struct ClosureHTTPTransport: HTTPTransport {
    let send: @Sendable (URLRequest) async throws -> HTTPResponse
    func send(_ request: URLRequest) async throws -> HTTPResponse { try await send(request) }
}
private actor MusixmatchSerialTransport: HTTPTransport {
    let underlying: any HTTPTransport
    let interval: TimeInterval
    let sleep: @Sendable (TimeInterval) async throws -> Void
    private var tail: Task<HTTPResponse, Error>?
    init(underlying: any HTTPTransport, interval: TimeInterval, sleep: @escaping @Sendable (TimeInterval) async throws -> Void) { self.underlying = underlying; self.interval = interval; self.sleep = sleep }
    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let previous = tail, transport = underlying, delay = interval, sleeper = sleep
        let task = Task<HTTPResponse, Error> {
            if let previous { _ = await previous.result; try Task.checkCancellation(); try await sleeper(delay) }
            try Task.checkCancellation(); return try await transport.send(request)
        }
        tail = task
        return try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
    }
}

import Foundation

public actor KugouAPI {
    private let client: WebClient
    public init(transport: any HTTPTransport = URLSessionTransport()) { client = WebClient(transport: transport) }
    public func getSearchSong(keywords: String) async throws -> JSONValue {
        try await client.json(WebClient.request("https://mobilecdn.kugou.com/api/v3/search/song", query: ["format": "json", "keyword": keywords, "page": "1", "pagesize": "20", "showtype": "1"]))
    }
    /// Duration is milliseconds, matching the C# API.
    public func getSearchLyrics(keywords: String? = nil, duration: Int? = nil, hash: String? = nil) async throws -> JSONValue {
        var query = ["ver": "1", "man": "yes", "client": "pc", "keyword": keywords ?? "", "hash": hash ?? ""]
        if let duration { query["duration"] = String(duration) }
        return try await client.json(WebClient.request("https://lyrics.kugou.com/search", query: query))
    }
    public func download(id: String, accessKey: String) async throws -> JSONValue {
        try await client.json(WebClient.request("https://lyrics.kugou.com/download", query: ["ver": "1", "client": "pc", "id": id, "accesskey": accessKey, "fmt": "krc", "charset": "utf8"]))
    }
    public func getEncryptedLyrics(id: String, accessKey: String) async throws -> String? { try await download(id: id, accessKey: accessKey)["content"].stringValue }
    public func getLyrics(id: String, accessKey: String) async throws -> String? {
        guard let content = try await getEncryptedLyrics(id: id, accessKey: accessKey) else { return nil }
        guard let data = Data(base64Encoded: content) else { throw WebAPIError.invalidResponse("KRC base64") }
        return try LyricsCrypto.decodeKRC(data)
    }
}

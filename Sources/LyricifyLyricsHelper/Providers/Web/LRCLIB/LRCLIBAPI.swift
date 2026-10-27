import Foundation

public actor LRCLIBAPI {
    private let client: WebClient
    private let baseURL: String
    public init(transport: any HTTPTransport = URLSessionTransport(), baseURL: String = "https://lrclib.net/api") {
        client = WebClient(transport: transport); self.baseURL = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
    /// Free-text search across title and artist for a user-entered query.
    public func search(query: String) async throws -> JSONValue {
        try await fetch("/search", fields: ["q": query])
    }
    public func search(trackName: String, artistName: String? = nil, albumName: String? = nil, duration: Double? = nil) async throws -> JSONValue {
        try await fetch("/search", fields: fields(trackName: trackName, artistName: artistName, albumName: albumName, duration: duration))
    }
    public func get(trackName: String, artistName: String, albumName: String? = nil, duration: Double? = nil) async throws -> JSONValue {
        try await fetch("/get", fields: fields(trackName: trackName, artistName: artistName, albumName: albumName, duration: duration))
    }
    public func getByID(_ id: Int) async throws -> JSONValue { try await fetch("/get/\(id)", fields: [:]) }
    private func fields(trackName: String, artistName: String?, albumName: String?, duration: Double?) -> [String: String] {
        var query = ["track_name": trackName]
        if let artistName, !artistName.isEmpty { query["artist_name"] = artistName }
        if let albumName, !albumName.isEmpty { query["album_name"] = albumName }
        if let duration { query["duration"] = String(duration) }
        return query
    }
    private func fetch(_ path: String, fields: [String: String]) async throws -> JSONValue {
        try await client.json(WebClient.request(baseURL + path, query: fields,
            headers: ["User-Agent": "Lyricify-Lyrics-Helper-Swift (https://github.com/WXRIW/Lyricify-Lyrics-Helper)"]))
    }
}

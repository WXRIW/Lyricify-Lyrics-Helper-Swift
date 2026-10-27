// Swift adaptation of Lyricify Lyrics Helper (Apache-2.0), upstream 3fc579b.
import Foundation

public struct SodaMusicSearchResult: SearchResult {
    public var fields: SearchResultFields
    public let searcher: any Searcher
    public let raw: JSONValue
    public let id: String
    public init(title: String, artists: [String], album: String, albumArtists: [String]? = nil, durationMs: Int?, id: String, raw: JSONValue = .null, searcher: any Searcher = SodaMusicSearcher()) {
        fields = .init(title: title, artists: artists, album: album, albumArtists: albumArtists, durationMs: durationMs)
        self.searcher = searcher; self.raw = raw
        self.id = id
    }
    public init(result: JSONValue, searcher: any Searcher = SodaMusicSearcher()) throws {
        let track = try SearcherUtilities.required(result["entity"]["track"], name: "Soda track")
        let artists = try SearcherUtilities.artists(track["artists"])
        let album = try SearcherUtilities.required(track["album"], name: "Soda album")
        self.init(title: track["name"].stringValue ?? "", artists: artists, album: album["name"].stringValue ?? "",
            durationMs: SearcherUtilities.int32(track["duration"].intValue ?? 0), id: track["id"].stringValue ?? "", raw: result, searcher: searcher)
    }
}

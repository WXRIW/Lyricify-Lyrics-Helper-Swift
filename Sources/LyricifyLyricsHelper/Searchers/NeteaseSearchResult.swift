// Swift adaptation of Lyricify Lyrics Helper (Apache-2.0), upstream 3fc579b.
import Foundation

public struct NeteaseSearchResult: SearchResult {
    public var fields: SearchResultFields
    public let searcher: any Searcher
    public let raw: JSONValue
    public let id: String
    public init(title: String, artists: [String], album: String, albumArtists: [String]? = nil, durationMs: Int?, id: String, raw: JSONValue = .null, searcher: any Searcher = NeteaseSearcher()) {
        fields = .init(title: title, artists: artists, album: album, albumArtists: albumArtists, durationMs: durationMs)
        self.searcher = searcher; self.raw = raw
        self.id = id
    }
    public init(song: JSONValue, searcher: any Searcher = NeteaseSearcher()) throws {
        let artists = try SearcherUtilities.artists(song["artists"].isNull ? song["ar"] : song["artists"])
        let album = try SearcherUtilities.required(song["album"].isNull ? song["al"] : song["album"], name: "Netease album")
        self.init(title: song["name"].stringValue ?? "", artists: artists, album: album["name"].stringValue ?? "",
            durationMs: SearcherUtilities.int32(song["duration"].intValue ?? song["dt"].intValue ?? 0), id: song["id"].stringValue ?? "", raw: song, searcher: searcher)
    }
}

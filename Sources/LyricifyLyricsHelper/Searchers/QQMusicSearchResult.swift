// Swift adaptation of Lyricify Lyrics Helper (Apache-2.0), upstream 3fc579b.
import Foundation

public struct QQMusicSearchResult: SearchResult {
    public var fields: SearchResultFields
    public let searcher: any Searcher
    public let raw: JSONValue
    public let id: String
    public let mid: String
    public init(title: String, artists: [String], album: String, albumArtists: [String]? = nil, durationMs: Int?, id: String, mid: String, raw: JSONValue = .null, searcher: any Searcher = QQMusicSearcher()) {
        fields = .init(title: title, artists: artists, album: album, albumArtists: albumArtists, durationMs: durationMs)
        self.searcher = searcher; self.raw = raw
        self.id = id; self.mid = mid
    }
    public init(song: JSONValue, searcher: any Searcher = QQMusicSearcher()) throws {
        let artists = try SearcherUtilities.artists(song["singer"])
        let album = try SearcherUtilities.required(song["album"], name: "QQ album")
        self.init(title: song["title"].stringValue ?? "", artists: artists, album: album["title"].stringValue ?? "",
            durationMs: SearcherUtilities.milliseconds(song["interval"].intValue ?? 0), id: song["id"].stringValue ?? "", mid: song["mid"].stringValue ?? "", raw: song, searcher: searcher)
    }
}

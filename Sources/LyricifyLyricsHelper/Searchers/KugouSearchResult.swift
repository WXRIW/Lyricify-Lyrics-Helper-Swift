// Swift adaptation of Lyricify Lyrics Helper (Apache-2.0), upstream 3fc579b.
import Foundation

public struct KugouSearchResult: SearchResult {
    public var fields: SearchResultFields
    public let searcher: any Searcher
    public let raw: JSONValue
    public let hash: String
    public init(title: String, artists: [String], album: String, albumArtists: [String]? = nil, durationMs: Int?, hash: String, raw: JSONValue = .null, searcher: any Searcher = KugouSearcher()) {
        fields = .init(title: title, artists: artists, album: album, albumArtists: albumArtists, durationMs: durationMs)
        self.searcher = searcher; self.raw = raw
        self.hash = hash
    }
    public init(song: JSONValue, searcher: any Searcher = KugouSearcher()) throws {
        guard let singer = song["singername"].stringValue else { throw WebAPIError.invalidResponse("Kugou singername") }
        self.init(title: song["songname"].stringValue ?? "", artists: singer.components(separatedBy: "、"), album: song["album_name"].stringValue ?? "",
            durationMs: SearcherUtilities.milliseconds(song["duration"].intValue ?? 0), hash: song["hash"].stringValue ?? "", raw: song, searcher: searcher)
    }
}

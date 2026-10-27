// Swift adaptation of Lyricify Lyrics Helper (Apache-2.0), upstream 3fc579b.
import Foundation

public struct LRCLIBSearchResult: SearchResult {
    public var fields: SearchResultFields
    public let searcher: any Searcher
    public let raw: JSONValue
    public let id: Int
    public init(title: String, artists: [String], album: String, albumArtists: [String]? = nil, durationMs: Int?, id: Int, raw: JSONValue = .null, searcher: any Searcher = LRCLIBSearcher()) {
        fields = .init(title: title, artists: artists, album: album, albumArtists: albumArtists, durationMs: durationMs)
        self.searcher = searcher; self.raw = raw
        self.id = id
    }
    public init(item: JSONValue, searcher: any Searcher = LRCLIBSearcher()) throws {
        guard let artist = item["artistName"].stringValue else { throw WebAPIError.invalidResponse("LRCLIB artistName") }
        let milliseconds = (item["duration"].doubleValue ?? 0) * 1000
        guard milliseconds.isFinite, milliseconds >= Double(Int32.min), milliseconds <= Double(Int32.max) else { throw WebAPIError.invalidResponse("LRCLIB duration") }
        self.init(title: item["trackName"].stringValue ?? "", artists: SearcherUtilities.split(artist, separators: [", ", " & ", " feat. ", " ft. "]), album: item["albumName"].stringValue ?? "",
            durationMs: Int(milliseconds), id: item["id"].intValue ?? 0, raw: item, searcher: searcher)
    }
}

// Swift adaptation of Lyricify Lyrics Helper (Apache-2.0), upstream 3fc579b.
import Foundation

public struct MusixmatchSearchResult: SearchResult {
    public var fields: SearchResultFields
    public let searcher: any Searcher
    public let raw: JSONValue
    public let id: Int
    public let isrc: String
    public var vanityID: String
    public init(title: String, artists: [String], album: String, albumArtists: [String]? = nil, durationMs: Int?, id: Int, isrc: String, vanityID: String, raw: JSONValue = .null, searcher: any Searcher = MusixmatchSearcher()) {
        fields = .init(title: title, artists: artists, album: album, albumArtists: albumArtists, durationMs: durationMs)
        self.searcher = searcher; self.raw = raw
        self.id = id; self.isrc = isrc; self.vanityID = vanityID
    }
    public init(track: JSONValue, searcher: any Searcher = MusixmatchSearcher()) throws {
        guard let artist = track["artist_name"].stringValue else { throw WebAPIError.invalidResponse("Musixmatch artist_name") }
        self.init(title: track["track_name"].stringValue ?? "", artists: SearcherUtilities.split(artist, separators: [" feat. ", " & "]), album: track["album_name"].stringValue ?? "",
            durationMs: SearcherUtilities.milliseconds(track["track_length"].intValue ?? 0), id: track["track_id"].intValue ?? 0, isrc: track["track_isrc"].stringValue ?? "", vanityID: track["commontrack_vanity_id"].stringValue ?? "", raw: track, searcher: searcher)
    }
}

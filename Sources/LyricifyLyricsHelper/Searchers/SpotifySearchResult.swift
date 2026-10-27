// Swift adaptation of Lyricify Lyrics Helper (Apache-2.0), upstream 3fc579b.
import Foundation

public struct SpotifySearchResult: SearchResult {
    public var fields: SearchResultFields
    public let searcher: any Searcher
    public let raw: JSONValue
    public let id: String
    public init(title: String, artists: [String], album: String, albumArtists: [String]? = nil, durationMs: Int?, id: String, raw: JSONValue = .null, searcher: any Searcher = SpotifySearcher()) {
        fields = .init(title: title, artists: artists, album: album, albumArtists: albumArtists, durationMs: durationMs)
        self.searcher = searcher; self.raw = raw
        self.id = id
    }
    public init(track: JSONValue, searcher: any Searcher = SpotifySearcher()) {
        let artists = (track["artists"].arrayValue ?? []).compactMap { $0["name"].stringValue }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let albumArtists = track["album"]["artists"].arrayValue.map { $0.compactMap { $0["name"].stringValue }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
        self.init(title: track["name"].stringValue ?? "", artists: artists, album: track["album"]["name"].stringValue ?? "", albumArtists: albumArtists,
            durationMs: track["duration_ms"].intValue, id: track["id"].stringValue ?? "", raw: track, searcher: searcher)
    }
    public init(candidate: SpotifyTrackCandidate, searcher: any Searcher = SpotifySearcher()) {
        let names = candidate.artistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : candidate.artistName.components(separatedBy: ", ").filter { !$0.isEmpty }
        self.init(title: candidate.title, artists: ArtistHelper.toChineselizeArtists(names), album: candidate.albumName,
            durationMs: candidate.durationMs ?? 0, id: candidate.id, raw: candidate.raw, searcher: searcher)
    }
}

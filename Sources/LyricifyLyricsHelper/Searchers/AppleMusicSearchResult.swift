// Swift adaptation of Lyricify Lyrics Helper (Apache-2.0), upstream 3fc579b.
import Foundation

public struct AppleMusicSearchResult: SearchResult {
    public var fields: SearchResultFields
    public let searcher: any Searcher
    public let raw: JSONValue
    public let id: String
    public init(title: String, artists: [String], album: String, albumArtists: [String]? = nil, durationMs: Int?, id: String, raw: JSONValue = .null, searcher: any Searcher = AppleMusicSearcher()) {
        fields = .init(title: title, artists: artists, album: album, albumArtists: albumArtists, durationMs: durationMs)
        self.searcher = searcher; self.raw = raw
        self.id = id
    }
    public init(song: JSONValue, searcher: any Searcher = AppleMusicSearcher()) {
        let attributes = song["attributes"]
        self.init(title: attributes["name"].stringValue ?? "", artists: Self.splitArtists(attributes["artistName"].stringValue ?? ""), album: attributes["albumName"].stringValue ?? "",
            durationMs: attributes["durationInMillis"].intValue ?? 0, id: song["id"].stringValue ?? "", raw: song, searcher: searcher)
    }
    private static func splitArtists(_ input: String) -> [String] {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        var parts = input.components(separatedBy: ", ").filter { !$0.isEmpty }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let last = parts.last, let range = last.range(of: " & ", options: .backwards) {
            parts.removeLast()
            for value in [String(last[..<range.lowerBound]), String(last[range.upperBound...])] {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { parts.append(trimmed) }
            }
        }
        return parts
    }
}

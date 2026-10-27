// Swift adaptation of Lyricify Lyrics Helper (Apache-2.0), upstream 3fc579b.
import Foundation

public enum Searchers: Int, Codable, CaseIterable, Sendable {
    case qqMusic = 0, netease, kugou, musixmatch, sodaMusic, appleMusic, spotify, lrclib
}

public struct SearchResultFields: Codable, Equatable, Sendable {
    public var title: String
    public var artists: [String]
    public var album: String
    public var albumArtists: [String]?
    public var durationMs: Int?
    public var matchType: CompareHelper.MatchType?
    public init(title: String, artists: [String], album: String, albumArtists: [String]? = nil, durationMs: Int?, matchType: CompareHelper.MatchType? = nil) {
        self.title = title; self.artists = artists; self.album = album; self.albumArtists = albumArtists
        self.durationMs = durationMs; self.matchType = matchType
    }
}

public protocol SearchResult: Sendable {
    var fields: SearchResultFields { get set }
    var searcher: any Searcher { get }
    /// Unmodified service candidate, including source-specific IDs and extra fields.
    var raw: JSONValue { get }
}
public extension SearchResult {
    var title: String { fields.title }
    var artists: [String] { fields.artists }
    var artist: String { artists.joined(separator: ", ") }
    var album: String { fields.album }
    var albumArtists: [String]? { fields.albumArtists }
    var albumArtist: String? { (albumArtists ?? []).joined(separator: ", ") }
    var durationMs: Int? { fields.durationMs }
    var searcherType: Searchers { searcher.searcherType }
    var matchType: CompareHelper.MatchType? {
        get { fields.matchType }
        set { fields.matchType = newValue }
    }
}

public protocol Searcher: Sendable {
    var name: String { get }
    var displayName: String { get }
    var searcherType: Searchers { get }
    func searchForResults(_ searchString: String) async throws -> [any SearchResult]?
    func searchForResults(_ track: any ITrackMetadata, fullSearch: Bool) async throws -> [any SearchResult]
    func searchForResult(_ track: any ITrackMetadata, minimumMatch: CompareHelper.MatchType?) async throws -> (any SearchResult)?
}
public extension Searcher {
    func searchForResults(_ track: any ITrackMetadata) async throws -> [any SearchResult] {
        try await searchForResults(track, fullSearch: false)
    }
    func searchForResult(_ track: any ITrackMetadata) async throws -> (any SearchResult)? {
        try await searchForResult(track, minimumMatch: nil)
    }
    func searchForResult(_ track: any ITrackMetadata, minimumMatch: CompareHelper.MatchType?) async throws -> (any SearchResult)? {
        var result = try await searchForResults(track, fullSearch: false)
        if result.isEmpty || minimumMatch.map({ (result.first?.matchType?.rawValue ?? Int.min) < $0.rawValue }) == true {
            result = try await searchForResults(track, fullSearch: true)
        }
        guard let first = result.first else { return nil }
        if let minimumMatch, (first.matchType?.rawValue ?? Int.min) < minimumMatch.rawValue { return nil }
        return first
    }
    func searchForResults(_ track: any ITrackMetadata, fullSearch: Bool) async throws -> [any SearchResult] {
        let artists = (track.artist ?? "").replacingOccurrences(of: ", ", with: " ")
        var query = SearcherUtilities.query("\(track.title ?? "") \(artists) \(track.album ?? "")")
        var output: [any SearchResult] = []
        // Preserve the upstream loop's two executed levels. The title-only
        // string is computed at level 2 but the original loop never sends it.
        for level in 1...2 {
            try Task.checkCancellation()
            let result = try await searchForResults(query)
            if let result { output.append(contentsOf: result) }
            guard fullSearch || result?.isEmpty != false else { break }
            var title = track.title ?? ""
            for marker in ["(feat.", " - feat."] {
                if let range = title.range(of: marker) { title = String(title[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines) }
            }
            let next = SearcherUtilities.query(level == 1 ? "\(title) \(artists)" : title)
            guard !next.utf16.elementsEqual(query.utf16) else { break }
            query = next
        }
        return SearcherUtilities.scored(output, against: track)
    }
}

enum SearcherUtilities {
    static func query(_ value: String) -> String { value.replacingOccurrences(of: " - ", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) }
    static func scored(_ results: [any SearchResult], against track: any ITrackMetadata) -> [any SearchResult] {
        let values = results.map { result -> any SearchResult in
            var copy = result; copy.matchType = CompareHelper.compareTrack(track, copy); return copy
        }
        // Equal scores keep source order. .NET List.Sort does not promise a
        // tie order; the Swift API deliberately makes this edge deterministic.
        return values.enumerated().sorted {
            let lhs = $0.element.matchType?.rawValue ?? Int.min, rhs = $1.element.matchType?.rawValue ?? Int.min
            return lhs == rhs ? $0.offset < $1.offset : lhs > rhs
        }.map(\.element)
    }
    static func rethrowCancellation(_ error: Error) throws {
        if error is CancellationError { throw CancellationError() }
        if let error = error as? URLError, error.code == .cancelled { throw CancellationError() }
        try Task.checkCancellation()
    }
    static func required(_ value: JSONValue, name: String) throws -> JSONValue {
        guard !value.isNull else { throw WebAPIError.invalidResponse(name) }; return value
    }
    static func artists(_ value: JSONValue) throws -> [String] {
        guard let values = value.arrayValue else { throw WebAPIError.invalidResponse("Artist array") }
        return values.map { $0["name"].stringValue ?? "" }
    }
    static func split(_ text: String, separators: [String]) -> [String] {
        var pieces = [text]
        for separator in separators { pieces = pieces.flatMap { $0.components(separatedBy: separator) } }
        return pieces.filter { !$0.isEmpty }
    }
    static func int32(_ value: Int) -> Int { Int(Int32(truncatingIfNeeded: value)) }
    static func milliseconds(_ seconds: Int) -> Int { int32(seconds &* 1000) }
}

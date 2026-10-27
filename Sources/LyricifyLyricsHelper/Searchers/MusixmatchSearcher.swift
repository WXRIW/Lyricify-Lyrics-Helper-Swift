import Foundation

public actor MusixmatchSearcher: Searcher {
    public nonisolated let name = "Musixmatch"
    public nonisolated let displayName = "Musixmatch"
    public nonisolated let searcherType = Searchers.musixmatch
    private let api: MusixmatchAPI
    public init(api: MusixmatchAPI = MusixmatchAPI()) { self.api = api }
    public init(transport: any HTTPTransport, options: MusixmatchOptions) { api = MusixmatchAPI(transport: transport, options: options) }
    public func searchForResults(track: String, artist: String, durationMs: Int? = nil) async throws -> [any SearchResult]? {
        do {
            guard let response = try await api.getTrack(track: track, artist: artist, duration: durationMs.map { $0 / 1000 }),
                  !response["message"]["body"]["track"].isNull else { return nil }
            var result = try MusixmatchSearchResult(track: response["message"]["body"]["track"], searcher: self)
            result.matchType = Self.confidence(response["message"]["header"]["confidence"].intValue ?? 0)
            return [result]
        } catch { try SearcherUtilities.rethrowCancellation(error); return nil }
    }
    public func searchForResults(_ track: any ITrackMetadata, fullSearch: Bool) async throws -> [any SearchResult] {
        try await searchForResults(track: track.title ?? "", artist: track.artist ?? "", durationMs: track.durationMs) ?? []
    }
    public func searchForResult(_ track: any ITrackMetadata, minimumMatch: CompareHelper.MatchType?) async throws -> (any SearchResult)? {
        let values = try await searchForResults(track, fullSearch: false)
        guard let first = values.first else { return nil }
        if let minimumMatch, (first.matchType?.rawValue ?? Int.min) < minimumMatch.rawValue { return nil }
        return first
    }
    public func searchForResults(_ searchString: String) async throws -> [any SearchResult]? {
        try await searchForResultsAsync(keyword: searchString)
    }
    public func searchForResultsAsync(keyword: String? = nil, track: String? = nil, artist: String? = nil, durationMs: Int? = nil) async throws -> [any SearchResult] {
        let seconds = durationMs.flatMap { $0 > 0 ? $0 / 1000 : nil }
        let tracks = try await api.searchTracks(keyword: keyword, track: track, artist: artist, duration: seconds)
        try Task.checkCancellation()
        let values: [any SearchResult] = try tracks.map { try MusixmatchSearchResult(track: $0, searcher: self) }
        guard let track, !track.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return values }
        return SearcherUtilities.scored(values, against: TrackMetadata(title: track, artist: artist, durationMs: durationMs))
    }
    public nonisolated static func confidence(_ value: Int) -> CompareHelper.MatchType {
        switch value {
        case 1000: return .perfect
        case 950...: return .veryHigh
        case 900...: return .high
        case 750...: return .prettyHigh
        case 600...: return .medium
        case 400...: return .low
        case 200...: return .veryLow
        default: return .noMatch
        }
    }
}

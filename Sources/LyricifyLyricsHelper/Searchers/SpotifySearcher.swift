import Foundation

public actor SpotifySearcher: Searcher {
    public nonisolated let name = "Spotify"
    public nonisolated let displayName = "Spotify"
    public nonisolated let searcherType = Searchers.spotify
    private let api: SpotifyAPI
    public init(api: SpotifyAPI = SpotifyAPI()) { self.api = api }
    public func searchForResults(_ searchString: String) async throws -> [any SearchResult]? {
        do {
            let candidates = try await api.searchTrackCandidates(song: searchString, artist: "", limit: 20)
            guard !candidates.isEmpty else { return nil }
            return candidates.map { SpotifySearchResult(candidate: $0, searcher: self) }
        } catch { try propagate(error); return nil }
    }
    public func searchForResults(_ track: any ITrackMetadata, fullSearch: Bool) async throws -> [any SearchResult] {
        do {
            let candidates = try await api.searchTrackCandidates(song: track.title ?? "", artist: track.artist ?? "", limit: 20)
            return SearcherUtilities.scored(candidates.map { SpotifySearchResult(candidate: $0, searcher: self) }, against: track)
        } catch { try propagate(error); return [] }
    }
    public func searchForResult(_ track: any ITrackMetadata, minimumMatch: CompareHelper.MatchType?) async throws -> (any SearchResult)? {
        let results = try await searchForResults(track, fullSearch: false)
        return results.first { result in minimumMatch.map { (result.matchType?.rawValue ?? Int.min) >= $0.rawValue } ?? true }
    }
    private func propagate(_ error: Error) throws {
        try SearcherUtilities.rethrowCancellation(error)
        switch error {
        case WebAPIError.configuration, WebAPIError.httpStatus(401), WebAPIError.httpStatus(403): throw error
        default: break
        }
    }
}

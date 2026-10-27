import Foundation

public actor AppleMusicSearcher: Searcher {
    public nonisolated let name = "AppleMusic"
    public nonisolated let displayName = "Apple Music"
    public nonisolated let searcherType = Searchers.appleMusic
    private let api: AppleMusicAPI
    public init(api: AppleMusicAPI = AppleMusicAPI()) { self.api = api }
    public func searchForResults(_ searchString: String) async throws -> [any SearchResult]? {
        do {
            let response = try await api.search(keyword: searchString, limit: 20)
            guard let songs = response["results"]["songs"]["data"].arrayValue, !songs.isEmpty else { return nil }
            return songs.map { AppleMusicSearchResult(song: $0, searcher: self) }
        } catch { try SearcherUtilities.rethrowCancellation(error); return nil }
    }
}

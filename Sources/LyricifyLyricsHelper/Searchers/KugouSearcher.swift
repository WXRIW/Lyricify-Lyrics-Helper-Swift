import Foundation

public actor KugouSearcher: Searcher {
    public nonisolated let name = "Kugou"
    public nonisolated let displayName = "Kugou Music"
    public nonisolated let searcherType = Searchers.kugou
    private let api: KugouAPI
    public init(api: KugouAPI = KugouAPI()) { self.api = api }
    public func searchForResults(_ searchString: String) async throws -> [any SearchResult]? {
        do {
            let response = try await api.getSearchSong(keywords: searchString)
            guard let songs = response["data"]["info"].arrayValue else { return nil }
            var result: [any SearchResult] = []
            for song in songs {
                for item in [song] + (song["group"].arrayValue ?? []) { result.append(try KugouSearchResult(song: item, searcher: self)) }
            }
            return result
        } catch { try SearcherUtilities.rethrowCancellation(error); return nil }
    }
}

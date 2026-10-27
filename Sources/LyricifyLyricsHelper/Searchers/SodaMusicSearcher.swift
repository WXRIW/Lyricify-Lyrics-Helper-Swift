import Foundation

public actor SodaMusicSearcher: Searcher {
    public nonisolated let name = "SodaMusic"
    public nonisolated let displayName = "Soda Music"
    public nonisolated let searcherType = Searchers.sodaMusic
    private let api: SodaMusicAPI
    public init(api: SodaMusicAPI = SodaMusicAPI()) { self.api = api }
    public func searchForResults(_ searchString: String) async throws -> [any SearchResult]? {
        do {
            let response = try await api.search(keyword: searchString)
            guard let groups = response["result_groups"].arrayValue else { return nil }
            return try groups.flatMap { $0["data"].arrayValue ?? [] }.filter {
                $0["meta"]["item_type"].stringValue == "track" && !$0["entity"]["track"].isNull
            }.map { try SodaMusicSearchResult(result: $0, searcher: self) }
        } catch { try SearcherUtilities.rethrowCancellation(error); return nil }
    }
}

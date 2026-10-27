import Foundation

public actor LRCLIBSearcher: Searcher {
    public nonisolated let name = "LRCLIB"
    public nonisolated let displayName = "LRCLIB"
    public nonisolated let searcherType = Searchers.lrclib
    private let api: LRCLIBAPI
    public init(api: LRCLIBAPI = LRCLIBAPI()) { self.api = api }
    public func searchForResults(_ searchString: String) async throws -> [any SearchResult]? {
        do {
            let parts = searchString.components(separatedBy: " ").filter { !$0.isEmpty }
            guard !parts.isEmpty else { return nil }
            var title = searchString, artist: String?
            if parts.count >= 2 {
                let middle = parts.count / 2
                title = parts.prefix(middle).joined(separator: " "); artist = parts.dropFirst(middle).joined(separator: " ")
            }
            let first: [JSONValue]?
            do { first = try await api.search(trackName: title, artistName: artist).arrayValue }
            catch { try SearcherUtilities.rethrowCancellation(error); first = nil }
            var result = first
            if result?.isEmpty != false { result = try await api.search(trackName: searchString).arrayValue }
            guard let result, !result.isEmpty else { return nil }
            return try result.map { try LRCLIBSearchResult(item: $0, searcher: self) }
        } catch { try SearcherUtilities.rethrowCancellation(error); return nil }
    }
}

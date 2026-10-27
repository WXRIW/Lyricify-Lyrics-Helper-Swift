import Foundation

public actor NeteaseSearcher: Searcher {
    public nonisolated let name = "Netease"
    public nonisolated let displayName = "Netease Cloud Music"
    public nonisolated let searcherType = Searchers.netease
    private let api: NeteaseAPI
    private var useNewSearchFirst = false
    public init(api: NeteaseAPI = NeteaseAPI()) { self.api = api }
    public func searchForResults(_ searchString: String) async throws -> [any SearchResult]? {
        var response: JSONValue?
        if useNewSearchFirst {
            do { response = try await api.searchNew(keyword: searchString) }
            catch {
                try SearcherUtilities.rethrowCancellation(error)
                useNewSearchFirst.toggle()
                do {
                    response = try await api.search(keyword: searchString, searchType: .song)
                    if response?["code"].intValue == -460 { throw WebAPIError.serviceStatus(-460, nil) }
                } catch { try SearcherUtilities.rethrowCancellation(error); useNewSearchFirst.toggle() }
            }
        } else {
            do {
                response = try await api.search(keyword: searchString, searchType: .song)
                if response?["code"].intValue == -460 { throw WebAPIError.serviceStatus(-460, nil) }
            } catch {
                try SearcherUtilities.rethrowCancellation(error)
                useNewSearchFirst.toggle()
                do { response = try await api.searchNew(keyword: searchString) }
                catch { try SearcherUtilities.rethrowCancellation(error) }
            }
        }
        guard let songs = response?["result"]["songs"].arrayValue else { return nil }
        do { return try songs.map { try NeteaseSearchResult(song: $0, searcher: self) } }
        catch { try SearcherUtilities.rethrowCancellation(error); return nil }
    }
}

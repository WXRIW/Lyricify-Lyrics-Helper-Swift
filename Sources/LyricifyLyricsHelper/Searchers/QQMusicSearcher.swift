import Foundation

public actor QQMusicSearcher: Searcher {
    public nonisolated let name = "QQ Music"
    public nonisolated let displayName = "QQ Music"
    public nonisolated let searcherType = Searchers.qqMusic
    private let api: QQMusicAPI
    public init(api: QQMusicAPI = QQMusicAPI()) { self.api = api }
    public func searchForResults(_ searchString: String) async throws -> [any SearchResult]? {
        do {
            if let result = try candidates(await api.searchMobile(keyword: searchString)), !result.isEmpty { return result }
        } catch { try SearcherUtilities.rethrowCancellation(error) }
        do { return try candidates(await api.search(keyword: searchString, searchType: .song)) }
        catch { try SearcherUtilities.rethrowCancellation(error); return nil }
    }
    private func candidates(_ response: JSONValue) throws -> [any SearchResult]? {
        let request = response["req_1"], data = request["data"]
        guard !response.isNull, !request.isNull, !data.isNull, (response["code"].intValue ?? 0) == 0,
              (request["code"].intValue ?? 0) == 0, (data["code"].intValue ?? 0) == 0,
              let songs = data["body"]["song"]["list"].arrayValue else { return nil }
        var output: [any SearchResult] = []
        for song in songs {
            for candidate in [song] + (song["grp"].arrayValue ?? song["group"].arrayValue ?? []) {
                guard let id = candidate["id"].stringValue, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      let mid = candidate["mid"].stringValue, !mid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                output.append(try QQMusicSearchResult(song: candidate, searcher: self))
            }
        }
        return output
    }
}

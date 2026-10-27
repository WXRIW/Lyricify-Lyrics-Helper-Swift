import Foundation

/// An explicitly owned registry replaces the upstream process-global clients.
/// Keep one registry per account/configuration and inject the same APIs used by providers.
public struct SearcherHelper: Sendable {
    public let qqMusicSearcher: QQMusicSearcher
    public let neteaseSearcher: NeteaseSearcher
    public let kugouSearcher: KugouSearcher
    public let musixmatchSearcher: MusixmatchSearcher
    public let sodaMusicSearcher: SodaMusicSearcher
    public let appleMusicSearcher: AppleMusicSearcher
    public let spotifySearcher: SpotifySearcher
    public let lrclibSearcher: LRCLIBSearcher
    public init(qqMusicAPI: QQMusicAPI = QQMusicAPI(), neteaseAPI: NeteaseAPI = NeteaseAPI(), kugouAPI: KugouAPI = KugouAPI(),
                musixmatchAPI: MusixmatchAPI = MusixmatchAPI(), sodaMusicAPI: SodaMusicAPI = SodaMusicAPI(), appleMusicAPI: AppleMusicAPI = AppleMusicAPI(),
                spotifyAPI: SpotifyAPI = SpotifyAPI(), lrclibAPI: LRCLIBAPI = LRCLIBAPI()) {
        qqMusicSearcher = QQMusicSearcher(api: qqMusicAPI); neteaseSearcher = NeteaseSearcher(api: neteaseAPI)
        kugouSearcher = KugouSearcher(api: kugouAPI); musixmatchSearcher = MusixmatchSearcher(api: musixmatchAPI)
        sodaMusicSearcher = SodaMusicSearcher(api: sodaMusicAPI); appleMusicSearcher = AppleMusicSearcher(api: appleMusicAPI)
        spotifySearcher = SpotifySearcher(api: spotifyAPI); lrclibSearcher = LRCLIBSearcher(api: lrclibAPI)
    }
    public func getSearcher(_ type: Searchers) -> any Searcher {
        switch type {
        case .qqMusic: return qqMusicSearcher
        case .netease: return neteaseSearcher
        case .kugou: return kugouSearcher
        case .musixmatch: return musixmatchSearcher
        case .sodaMusic: return sodaMusicSearcher
        case .appleMusic: return appleMusicSearcher
        case .spotify: return spotifySearcher
        case .lrclib: return lrclibSearcher
        }
    }
}
public enum SearchersHelper {
    public static func getSearcher(_ type: Searchers, using registry: SearcherHelper) -> any Searcher { registry.getSearcher(type) }
    public static func getNewSearcher(_ type: Searchers) -> any Searcher {
        switch type {
        case .qqMusic: return QQMusicSearcher()
        case .netease: return NeteaseSearcher()
        case .kugou: return KugouSearcher()
        case .musixmatch: return MusixmatchSearcher()
        case .sodaMusic: return SodaMusicSearcher()
        case .appleMusic: return AppleMusicSearcher()
        case .spotify: return SpotifySearcher()
        case .lrclib: return LRCLIBSearcher()
        }
    }
    public static func getSearchers(_ searcher: any Searcher) -> Searchers { searcher.searcherType }
}
public extension Searchers {
    func getSearcher(using registry: SearcherHelper) -> any Searcher { registry.getSearcher(self) }
    func getNewSearcher() -> any Searcher { SearchersHelper.getNewSearcher(self) }
}
public enum SearchHelper {
    public static func search(_ track: any ITrackMetadata, searcher: any Searcher, minimumMatch: CompareHelper.MatchType? = nil) async throws -> (any SearchResult)? {
        try await searcher.searchForResult(track, minimumMatch: minimumMatch)
    }
    public static func search(_ track: any ITrackMetadata, searcher: Searchers, using registry: SearcherHelper, minimumMatch: CompareHelper.MatchType? = nil) async throws -> (any SearchResult)? {
        try await registry.getSearcher(searcher).searchForResult(track, minimumMatch: minimumMatch)
    }
}
public typealias ISearcher = Searcher
public typealias ISearchResult = SearchResult

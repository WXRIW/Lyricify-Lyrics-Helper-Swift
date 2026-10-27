import Foundation

/// Own one registry per account. This replaces upstream static shared clients
/// while keeping the same eight provider entry points available to callers.
public struct ProviderHelper: Sendable {
    public let qqMusicAPI: QQMusicAPI
    public let neteaseAPI: NeteaseAPI
    public let kugouAPI: KugouAPI
    public let musixmatchAPI: MusixmatchAPI
    public let sodaMusicAPI: SodaMusicAPI
    public let appleMusicAPI: AppleMusicAPI
    public let spotifyAPI: SpotifyAPI
    public let lrclibAPI: LRCLIBAPI
    public init(qqMusicAPI: QQMusicAPI = QQMusicAPI(), neteaseAPI: NeteaseAPI = NeteaseAPI(), kugouAPI: KugouAPI = KugouAPI(),
                musixmatchAPI: MusixmatchAPI = MusixmatchAPI(), sodaMusicAPI: SodaMusicAPI = SodaMusicAPI(), appleMusicAPI: AppleMusicAPI = AppleMusicAPI(),
                spotifyAPI: SpotifyAPI = SpotifyAPI(), lrclibAPI: LRCLIBAPI = LRCLIBAPI()) {
        self.qqMusicAPI = qqMusicAPI; self.neteaseAPI = neteaseAPI; self.kugouAPI = kugouAPI; self.musixmatchAPI = musixmatchAPI
        self.sodaMusicAPI = sodaMusicAPI; self.appleMusicAPI = appleMusicAPI; self.spotifyAPI = spotifyAPI; self.lrclibAPI = lrclibAPI
    }
    public var searchers: SearcherHelper { .init(qqMusicAPI: qqMusicAPI, neteaseAPI: neteaseAPI, kugouAPI: kugouAPI, musixmatchAPI: musixmatchAPI, sodaMusicAPI: sodaMusicAPI, appleMusicAPI: appleMusicAPI, spotifyAPI: spotifyAPI, lrclibAPI: lrclibAPI) }
}

import Foundation

public enum LyricsTypes: Int, Codable, CaseIterable, Sendable {
    case unknown = 0, lyricifySyllable = 1, lyricifyLines = 2, lrc = 3, qrc = 4, krc = 5, yrc = 6, ttml = 7, spotify = 8, musixmatch = 9
}
public enum LyricsRawTypes: Int, Codable, CaseIterable, Sendable {
    case unknown = 0, lyricifySyllable = 1, lyricifyLines = 2, lrc = 3, qrc = 4, krc = 5, yrc = 6, ttml = 7, spotify = 8, musixmatch = 9, qrcFull = 10, yrcFull = 11, appleJson = 12
}
public enum SyncTypes: Int, Codable, CaseIterable, Sendable {
    case unknown = 0, syllableSynced = 1, lineSynced = 2, mixedSynced = 3, unsynced = 4
}
public enum LyricsAlignment: Int, Codable, CaseIterable, Sendable { case unspecified = 0, left = 1, right = 2 }

public struct LyricsAttribute: Codable, Hashable, Sendable {
    public var key: String
    public var value: String
    public init(key: String, value: String) { self.key = key; self.value = value }
}
public struct GeneralAdditionalInfo: Codable, Hashable, Sendable {
    public var attributes: [LyricsAttribute]?
    public init(attributes: [LyricsAttribute]? = nil) { self.attributes = attributes }
}
public struct KrcAdditionalInfo: Codable, Hashable, Sendable {
    public var attributes: [LyricsAttribute]?
    public var hash: String?
    public init(attributes: [LyricsAttribute]? = nil, hash: String? = nil) { self.attributes = attributes; self.hash = hash }
}
public struct SpotifyAdditionalInfo: Codable, Hashable, Sendable {
    public var provider: String?
    public var providerLyricsId: String?
    public var providerDisplayName: String?
    public var lyricsLanguage: String?
    public init(provider: String? = nil, providerLyricsId: String? = nil, providerDisplayName: String? = nil, lyricsLanguage: String? = nil) {
        self.provider = provider; self.providerLyricsId = providerLyricsId
        self.providerDisplayName = providerDisplayName; self.lyricsLanguage = lyricsLanguage
    }
}
public enum AdditionalFileInfo: Codable, Hashable, Sendable {
    case general(GeneralAdditionalInfo), krc(KrcAdditionalInfo), spotify(SpotifyAdditionalInfo)
    public var attributes: [LyricsAttribute]? {
        get { switch self { case .general(let value): return value.attributes; case .krc(let value): return value.attributes; case .spotify: return nil } }
        set { switch self {
        case .general(var value): value.attributes = newValue; self = .general(value)
        case .krc(var value): value.attributes = newValue; self = .krc(value)
        case .spotify: break
        } }
    }
}
public struct LyricsFileInfo: Codable, Hashable, Sendable {
    public var type: LyricsTypes
    public var syncTypes: SyncTypes
    public var additionalInfo: AdditionalFileInfo?
    public init(type: LyricsTypes = .unknown, syncTypes: SyncTypes = .unknown, additionalInfo: AdditionalFileInfo? = nil) {
        self.type = type; self.syncTypes = syncTypes; self.additionalInfo = additionalInfo
    }
}
public protocol ITrackMetadata: Sendable {
    var title: String? { get }
    var artist: String? { get }
    var album: String? { get }
    var albumArtist: String? { get }
    var durationMs: Int? { get }
    var isrc: String? { get }
    var language: [String]? { get }
}
public struct TrackMetadata: Codable, Hashable, Sendable, ITrackMetadata {
    public var title: String?
    public var artist: String?
    public var album: String?
    public var albumArtist: String?
    public var durationMs: Int?
    public var isrc: String?
    public var language: [String]?
    public init(title: String? = nil, artist: String? = nil, album: String? = nil, albumArtist: String? = nil, durationMs: Int? = nil, isrc: String? = nil, language: [String]? = nil) {
        self.title = title; self.artist = artist; self.album = album; self.albumArtist = albumArtist
        self.durationMs = durationMs; self.isrc = isrc; self.language = language
    }
}
public struct TrackMultiArtistMetadata: Codable, Hashable, Sendable, ITrackMetadata {
    public var title: String?
    public var artists: [String]
    public var album: String?
    public var albumArtists: [String]
    public var durationMs: Int?
    public var isrc: String?
    public var language: [String]?
    public var artist: String? {
        get { artists.joined(separator: ", ") }
        set { artists = (newValue ?? "").components(separatedBy: ", ") }
    }
    public var albumArtist: String? {
        get { albumArtists.joined(separator: ", ") }
        set { albumArtists = (newValue ?? "").components(separatedBy: ", ") }
    }
    public init(title: String? = nil, artists: [String] = [], album: String? = nil, albumArtists: [String] = [], durationMs: Int? = nil, isrc: String? = nil, language: [String]? = nil) {
        self.title = title; self.artists = artists; self.album = album; self.albumArtists = albumArtists
        self.durationMs = durationMs; self.isrc = isrc; self.language = language
    }
    public init(_ track: TrackMetadata) {
        self.init(title: track.title, artists: (track.artist ?? "").components(separatedBy: ", "), album: track.album, albumArtists: (track.albumArtist ?? "").components(separatedBy: ", "), durationMs: track.durationMs, isrc: track.isrc, language: track.language)
    }
    public var metadata: TrackMetadata { TrackMetadata(title: title, artist: artist, album: album, albumArtist: albumArtist, durationMs: durationMs, isrc: isrc, language: language) }
}
public struct SpotifyTrackMetadata: Codable, Hashable, Sendable, ITrackMetadata {
    public var track: TrackMultiArtistMetadata
    public var id: String?
    public var uri: String { "spotify:track:" + (id ?? "") }
    public init(track: TrackMultiArtistMetadata = .init(), id: String? = nil) { self.track = track; self.id = id }
    public var title: String? { get { track.title } set { track.title = newValue } }
    public var artist: String? { get { track.artist } set { track.artist = newValue } }
    public var artists: [String] { get { track.artists } set { track.artists = newValue } }
    public var album: String? { get { track.album } set { track.album = newValue } }
    public var albumArtist: String? { get { track.albumArtist } set { track.albumArtist = newValue } }
    public var albumArtists: [String] { get { track.albumArtists } set { track.albumArtists = newValue } }
    public var durationMs: Int? { get { track.durationMs } set { track.durationMs = newValue } }
    public var isrc: String? { get { track.isrc } set { track.isrc = newValue } }
    public var language: [String]? { get { track.language } set { track.language = newValue } }
}
public struct LyricsData: Codable, Hashable, Sendable {
    public var file: LyricsFileInfo?
    public var lines: [Line]?
    public var writers: [String]?
    public var trackMetadata: TrackMetadata?
    public init(file: LyricsFileInfo? = nil, lines: [Line]? = nil, writers: [String]? = nil, trackMetadata: TrackMetadata? = nil) {
        self.file = file; self.lines = lines; self.writers = writers; self.trackMetadata = trackMetadata
    }
}

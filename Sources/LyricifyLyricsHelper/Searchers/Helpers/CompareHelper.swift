// Swift adaptation of Lyricify Lyrics Helper (Apache-2.0), upstream 3fc579b.
import Foundation

public enum CompareHelper {
    public enum MatchType: Int, Codable, Sendable, CaseIterable, Comparable {
        case perfect = 100, veryHigh = 99, high = 95, prettyHigh = 90, medium = 70, low = 30, veryLow = 10, noMatch = -1
        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }
    public enum NameMatchType: Int, Codable, Sendable { case perfect = 0, veryHigh, high, medium, low, noMatch = -1 }
    public enum ArtistMatchType: Int, Codable, Sendable { case perfect = 0, veryHigh, high, medium, low, noMatch = -1 }
    public enum DurationMatchType: Int, Codable, Sendable { case perfect = 0, veryHigh, high, medium, low, noMatch = -1 }

    public static func compareTrack(_ track: any ITrackMetadata, _ result: any SearchResult) -> MatchType {
        let metadata = TrackMultiArtistMetadata.getTrackMultiArtistMetadata(track)
        let title = compareName(metadata.title, result.title), artist = compareArtist(metadata.artists, result.artists)
        let album = compareName(metadata.album, result.album), albumArtist = compareArtist(metadata.albumArtists, result.albumArtists)
        let duration = compareDuration(metadata.durationMs, result.durationMs)
        var total = Double(getMatchScore(title) + getMatchScore(artist))
        total += Double(getMatchScore(album)) * 0.4
        total += Double(getMatchScore(albumArtist)) * 0.2
        total += Double(getMatchScore(duration))
        var available = 14.0
        if album != nil { available += 0.4 * 7 }
        if albumArtist != nil { available += 0.2 * 7 }
        if duration != nil { available += 7 }
        total *= (1 + 1 + 0.4 + 0.2 + 1) * 7 / available
        switch total {
        case 21.nextUp...: return .perfect
        case 19.nextUp...: return .veryHigh
        case 17.nextUp...: return .high
        case 15.nextUp...: return .prettyHigh
        case 11.nextUp...: return .medium
        case 8.nextUp...: return .low
        case 3.nextUp...: return .veryLow
        default: return .noMatch
        }
    }
    public static func getMatchScore(_ type: NameMatchType?) -> Int { score(type?.rawValue) }
    public static func getMatchScore(_ type: ArtistMatchType?) -> Int { score(type?.rawValue) }
    public static func getMatchScore(_ type: DurationMatchType?) -> Int { score(type?.rawValue) }
    private static func score(_ raw: Int?) -> Int {
        switch raw { case 0: return 7; case 1: return 6; case 2: return 5; case 3: return 4; case 4: return 2; default: return 0 }
    }
}
public struct MatchTypeComparer: Sendable {
    public init() {}
    public func compare(_ lhs: CompareHelper.MatchType, _ rhs: CompareHelper.MatchType) -> Int {
        lhs == rhs ? 0 : lhs < rhs ? -1 : 1
    }
}

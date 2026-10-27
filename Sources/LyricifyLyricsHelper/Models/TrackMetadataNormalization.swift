import Foundation

public extension TrackMultiArtistMetadata {
    /// Normalize any host metadata implementation using the original comma-space
    /// artist separator. Existing multi-artist and Spotify models retain arrays.
    init(_ track: any ITrackMetadata) {
        self = Self.getTrackMultiArtistMetadata(track)
    }
    static func getTrackMultiArtistMetadata(_ track: any ITrackMetadata) -> TrackMultiArtistMetadata {
        if let value = track as? TrackMultiArtistMetadata { return value }
        if let value = track as? SpotifyTrackMetadata { return value.track }
        return .init(title: track.title, artists: (track.artist ?? "").components(separatedBy: ", "), album: track.album,
            albumArtists: (track.albumArtist ?? "").components(separatedBy: ", "), durationMs: track.durationMs, isrc: track.isrc, language: track.language)
    }
}

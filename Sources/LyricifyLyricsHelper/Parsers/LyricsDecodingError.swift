import Foundation

public enum LyricsDecodingError: Error, Equatable, LocalizedError, Sendable {
    case invalidFormat(String), emptyLyrics, tooLarge, crypto(String)
    public var errorDescription: String? {
        switch self {
        case .invalidFormat(let reason): return "Invalid lyric data: \(reason)"
        case .emptyLyrics: return "No lyric content"
        case .tooLarge: return "Lyric input exceeds the supported limit"
        case .crypto(let reason): return "Lyrics decoding failed: \(reason)"
        }
    }
}

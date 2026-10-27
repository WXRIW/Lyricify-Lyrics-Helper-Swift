import Foundation

public enum ParseHelper {
    public static func parseLyrics(_ lyrics: String) throws -> LyricsData? {
        try parseLyrics(lyrics, rawType: TypeHelper.getLyricsTypes(lyrics))
    }
    public static func parseLyrics(_ lyrics: String, rawType: LyricsRawTypes) throws -> LyricsData? {
        switch rawType {
        case .lyricifySyllable: return try LyricifySyllableParser.parse(lyrics)
        case .lyricifyLines: return try LyricifyLinesParser.parse(lyrics)
        case .lrc: return try LrcParser.parse(lyrics)
        case .qrc: return try QrcParser.parse(lyrics)
        case .krc: return try KrcParser.parse(lyrics)
        case .yrc: return try YrcParser.parse(lyrics)
        case .ttml: return TtmlParser.parse(lyrics)
        case .spotify: return try SpotifyParser.parse(lyrics)
        case .musixmatch: return try MusixmatchParser.parse(lyrics)
        case .unknown, .qrcFull, .yrcFull, .appleJson: return nil
        }
    }
}

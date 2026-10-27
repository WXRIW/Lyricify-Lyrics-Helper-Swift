import Foundation

public enum GenerateHelper {
    public static func generateString(_ lyrics: LyricsData, lyricsType: LyricsTypes, newline: String = "\n") -> String? {
        let result: String
        switch lyricsType {
        case .lyricifySyllable: result = LyricifySyllableGenerator.generate(lyrics, newline: newline)
        case .lyricifyLines: result = LyricifyLinesGenerator.generate(lyrics, newline: newline)
        case .lrc: result = LrcGenerator.generate(lyrics, newline: newline)
        case .qrc: result = QrcGenerator.generate(lyrics, newline: newline)
        case .krc: result = KrcGenerator.generate(lyrics, newline: newline)
        case .yrc: result = YrcGenerator.generate(lyrics, newline: newline)
        default: return nil
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : result
    }
}

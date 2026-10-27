import Foundation

public enum InstrumentalHelper {
    public static func isInstrumental(_ lyrics: LyricsData?) -> Bool {
        guard let lines = lyrics?.lines, lines.count == 1 else { return false }; return isInstrumental(lines[0].text)
    }
    public static func isInstrumental(_ text: String?) -> Bool {
        guard let text else { return false }
        return ["纯音乐，请欣赏", "此歌曲为没有填词的纯音乐，请您欣赏", "此歌曲为DJ舞曲，请您欣赏", "此歌曲为没有填词的DJ舞曲，请您欣赏"].contains(text)
    }
}
public extension LyricsData { var isInstrumental: Bool { InstrumentalHelper.isInstrumental(self) } }

import Foundation

public enum SyncDowngrade {
    public static func downgradeToLineSynced(_ list: inout [Line]) { list = list.map(downgradeToLineSynced) }
    public static func downgradeToLineSynced(_ line: Line) -> Line {
        var value = line
        value.subLine = line.subLine.map(downgradeToLineSynced)
        guard value.isSyllable, !value.syllables.isEmpty else { return value }
        let basic = value.asLineInfo
        if value.isFull || !value.pronunciations.isEmpty {
            return .fullLine(FullLineInfo(line: basic, translations: value.translations, pronunciation: value.pronunciationOverride, pronunciationLanguage: value.pronunciationLanguage, pronunciations: value.pronunciations))
        }
        return .line(basic)
    }
}

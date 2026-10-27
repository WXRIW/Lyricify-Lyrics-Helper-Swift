import Foundation

public enum Musixmatch {
    public static func standardizeMusixmatchLyrics(_ list: inout [Line]) {
        for index in list.indices { standardizeMusixmatchLyrics(&list[index]) }
    }
    public static func standardizeMusixmatchLyrics(_ line: inout SyllableLineInfo) {
        var wrapped = Line.syllable(line); standardizeMusixmatchLyrics(&wrapped); line.syllables = wrapped.syllables
    }
    public static func standardizeMusixmatchLyrics(_ line: inout Line) {
        guard line.isSyllable, !line.syllables.isEmpty, line.syllables.allSatisfy({ if case .syllable = $0 { return true }; return false }) else { return }
        var items = line.syllables, index = 1
        while index < items.count {
            if items[index].text.unicodeScalars.allSatisfy({ CharacterSet.whitespacesAndNewlines.contains($0) }) {
                items[index - 1].text += items[index].text; items.remove(at: index)
            } else { index += 1 }
        }
        line.syllables = SyllableWordMerger.merging(items)
    }
}

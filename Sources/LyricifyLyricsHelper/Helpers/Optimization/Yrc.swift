import Foundation

public enum Yrc {
    public static func standardizeYrcLyrics(_ list: inout [Line]) { for index in list.indices { standardizeYrcLyrics(&list[index]) } }
    public static func standardizeYrcLyrics(_ line: inout SyllableLineInfo) {
        var wrapped = Line.syllable(line); standardizeYrcLyrics(&wrapped); line.syllables = wrapped.syllables
    }
    public static func standardizeYrcLyrics(_ line: inout Line) {
        // Upstream expects raw leaves and throws on previously grouped input.
        // Value API keeps grouped input intact rather than partially mutating it.
        guard line.isSyllable, line.syllables.allSatisfy({ if case .syllable = $0 { return true }; return false }) else { return }
        var items = line.syllables
        standardize(&items, text: { $0.text }, append: { $0.text += $1 })
        line.syllables = items
    }
    /// Standardizes raw YRC leaves before they are grouped into display words.
    /// Times are in seconds and stay attached to each surviving leaf. Removed
    /// spaces and punctuation never extend the preceding leaf's timing.
    public static func standardizeYrcLyrics(_ pieces: inout [(String, TimeInterval, TimeInterval)]) {
        standardize(&pieces, text: { $0.0 }, append: { $0.0 += $1 })
    }
    private static func standardize<Fragment>(_ items: inout [Fragment], text: (Fragment) -> String,
                                               append: (inout Fragment, String) -> Void) {
        while items.last.map(text) == " " { items.removeLast() }
        var index = 0
        while index < items.count {
            let value = text(items[index])
            if value.isEmpty { items.remove(at: index); continue }
            // C# indexes UTF-16 code units rather than Swift grapheme clusters.
            let punctuation = index > 0 && value.utf16.count <= 2
                && value.utf16.first.map { [0x2C, 0x2E, 0x3F, 0x21, 0x22].contains(Int($0)) } == true
            if value == " " || punctuation {
                if index > 0 { append(&items[index - 1], value) }
                items.remove(at: index); continue
            }
            index += 1
        }
    }
}

import Foundation

public enum SyllableWordMerger {
    public static func merge(_ line: inout SyllableLineInfo) { line.syllables = merging(line.syllables) }
    public static func merge(_ line: inout Line) { guard line.isSyllable else { return }; line.syllables = merging(line.syllables) }
    public static func merging(_ syllables: [Syllable]) -> [Syllable] {
        guard syllables.count >= 2 else { return syllables }
        var result: [Syllable] = []
        for current in syllables {
            if let previous = result.last, !hasSharedPronunciation(previous), !hasSharedPronunciation(current), shouldMerge(previous.text, current.text) {
                if case .full(var group) = previous { group.subItems += current.leaves; result[result.count - 1] = .full(group) }
                else { result[result.count - 1] = .full(FullSyllableInfo(subItems: previous.leaves + current.leaves)) }
            } else { result.append(current) }
        }
        return result
    }
    public static func isChineseOrJapaneseCharacter(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return (0x4e00...0x9fff).contains(value) || (0x3400...0x4dbf).contains(value) || (0x3040...0x309f).contains(value) || (0x30a0...0x30ff).contains(value) || (0x31f0...0x31ff).contains(value)
    }
    private static func hasSharedPronunciation(_ item: Syllable) -> Bool {
        if case .full(let group) = item { return !group.groupPronunciations.isEmpty }; return false
    }
    private static func shouldMerge(_ previous: String, _ current: String) -> Bool {
        guard let last = previous.unicodeScalars.last, let first = current.unicodeScalars.first,
              !CharacterSet.whitespacesAndNewlines.contains(last), !CharacterSet.whitespacesAndNewlines.contains(first),
              !previous.unicodeScalars.contains(where: isChineseOrJapaneseCharacter), !current.unicodeScalars.contains(where: isChineseOrJapaneseCharacter) else { return false }
        return previous.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) } && current.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
    }
}

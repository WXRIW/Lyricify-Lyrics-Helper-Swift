import Foundation

public enum PronunciationHelper {
    public static func getPronunciations(_ line: Line) -> Pronunciations { line.pronunciations }
    public static func getPronunciations(_ syllable: Syllable) -> Pronunciations { syllable.pronunciations }
    public static func getPronunciation(_ line: Line, language: String? = nil) -> String? {
        if let language { return line.pronunciations[language]?.joined() }; return line.pronunciation
    }
    public static func getPronunciation(_ syllable: Syllable, language: String? = nil) -> String? {
        if let language { return syllable.pronunciations[language]?.joined() }
        return getDefaultPronunciation(syllable.pronunciations)
    }
    public static func getDefaultPronunciation(_ data: Pronunciations, language: String? = nil) -> String? {
        if let language, let values = data[language] { return values.joined() }
        let preferred = data.entries.first { $0.language.split(separator: "-").contains { $0.caseInsensitiveCompare("Latn") == .orderedSame } }
        return (preferred ?? data.entries.first)?.values.joined()
    }
    public static func aggregate(_ syllables: [Syllable], overrides: Pronunciations = [:]) -> Pronunciations {
        var result = Pronunciations()
        for syllable in syllables {
            for entry in syllable.pronunciations { result.append(entry.values, for: entry.language) }
        }
        for entry in overrides { result[entry.language] = entry.values }
        return result
    }
    public static func clone(_ source: SyllableInfo, text: String? = nil) -> SyllableInfo {
        var result = source; if let text { result.text = text }; return result
    }
    public static func copyPronunciations(from source: Syllable, to target: inout Syllable) {
        if case .full(let sourceGroup) = source, case .full(var targetGroup) = target {
            targetGroup.groupPronunciations = sourceGroup.groupPronunciations; target = .full(targetGroup)
        } else { target.pronunciations = source.pronunciations }
    }
    public static func copyPronunciations(from source: Line, to target: inout Line) {
        if target.isSyllable, source.isSyllable {
            if case .fullSyllable(let full) = source { target.pronunciations = full.unassignedPronunciations }
            else { target.pronunciations = [:] }
        } else { target.pronunciations = source.pronunciations }
        target.pronunciationLanguage = source.pronunciationLanguage
        target.pronunciationOverride = source.pronunciationOverride
    }
}

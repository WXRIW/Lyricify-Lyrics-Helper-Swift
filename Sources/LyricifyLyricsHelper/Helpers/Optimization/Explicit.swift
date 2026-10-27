import Foundation

public enum Explicit {
    public static func clean(_ text: String, strong: Bool = false) -> String {
        var value = strong ? fixExplicit(text) : text
        for pair in strong ? strongReplacements : normalReplacements { value = value.replacingOccurrences(of: pair.0, with: pair.1) }
        let replacements = strong ? [("ass", "***"), ("Ass", "***"), ("hoe", "***")] : [("ass", "a*s"), ("Ass", "A*s"), ("hoe", "h*e")]
        for pair in replacements {
            let regex = try! NSRegularExpression(pattern: "(?<![^ -])" + pair.0 + "(?![^ -])")
            value = regex.stringByReplacingMatches(in: value, range: NSRange(value.startIndex..., in: value), withTemplate: pair.1)
        }
        return value
    }
    public static func fixExplicit(_ text: String) -> String {
        var value = text
        for (pattern, replacement) in restoreReplacements {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { continue }
            for match in regex.matches(in: value, range: NSRange(value.startIndex..., in: value)).reversed() {
                let source = value as NSString
                let first = source.substring(with: match.range).first
                let substitute = first?.isUppercase == true ? StringHelper.toUpperFirst(replacement) : replacement
                value = source.replacingCharacters(in: match.range, with: substitute)
            }
        }
        return value
    }
}

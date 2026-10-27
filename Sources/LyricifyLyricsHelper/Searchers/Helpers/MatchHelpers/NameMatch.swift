import Foundation

public extension CompareHelper {
    static func compareName(_ lhs: String?, _ rhs: String?) -> NameMatchType? {
        guard let lhs, let rhs, !lhs.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !rhs.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        func normalize(_ input: String) -> String {
            var value = ChineseHelper.toSC(input, force: true).lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            for (a, b) in [("’", "'"), ("，", ","), ("（", "("), ("）", ")"), ("[", "("), ("]", ")")] { value = value.replacingOccurrences(of: a, with: b) }
            value = StringHelper.removeDuoSpaces(value)
            for (a, b) in [(" (", "("), ("( ", "("), (" )", ")")] { value = value.replacingOccurrences(of: a, with: b) }
            return value
        }
        // C# string equality compares UTF-16 code units, without canonical composition.
        func equal(_ a: String?, _ b: String?) -> Bool {
            guard let a, let b else { return a == nil && b == nil }
            return a.utf16.elementsEqual(b.utf16)
        }
        var first = normalize(lhs), second = normalize(rhs)
        if equal(first, second) { return .perfect }
        first = first.replacingOccurrences(of: "acoustic version", with: "acoustic")
        second = second.replacingOccurrences(of: "acoustic version", with: "acoustic")
        func acoustic(_ value: String) -> String { (value.replacingOccurrences(of: " - ", with: " (").trimmingCharacters(in: .whitespacesAndNewlines) + ")").replacingOccurrences(of: " ", with: "") }
        if equal(acoustic(first), acoustic(second)) { return .veryHigh }
        func prefix(_ value: String, _ marker: String) -> String? { value.range(of: marker).map { String(value[..<$0.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines) } }
        func special(_ marker: String) -> Bool {
            let a = prefix(first, "(" + marker), b = prefix(second, "(" + marker)
            return a != nil && b == nil && equal(a, second) || b != nil && a == nil && equal(b, first)
        }
        func single(_ marker: String) -> Bool {
            let a = prefix(first, "(" + marker), b = prefix(second, "(" + marker)
            return a != nil && b != nil && equal(a, b)
        }
        func duo(_ one: String, _ two: String) -> Bool {
            let a = prefix(first, "(" + one), b = prefix(second, "(" + two)
            let c = prefix(first, "(" + two), d = prefix(second, "(" + one)
            return a != nil && b != nil && equal(a, b) || c != nil && d != nil && equal(c, d)
        }
        if ["deluxe", "explicit", "special edition", "bonus track", "feat", "with"].contains(where: special) { return .veryHigh }
        if duo("feat", "explicit") || duo("with", "explicit") || single("feat") || single("with") { return .high }
        if let a = prefix(first, "("), !second.contains("("), equal(a, second) { return .medium }
        if let b = prefix(second, "("), !first.contains("("), equal(b, first) { return .medium }
        let a = Array(first.utf16), b = Array(second.utf16)
        if a.count == b.count && !a.isEmpty {
            let equal = zip(a, b).filter { $0 == $1 }.count, ratio = Double(equal) / Double(a.count)
            if ratio >= 0.8 && a.count >= 4 || ratio >= 0.5 && a.count >= 2 && a.count <= 3 { return .high }
        }
        let similarity = StringHelper.computeTextSame(first, second, isCase: true)
        if similarity > 90 { return .veryHigh }
        if similarity > 80 { return .high }
        if similarity > 68 { return .medium }
        if similarity > 55 { return .low }
        return .noMatch
    }
}

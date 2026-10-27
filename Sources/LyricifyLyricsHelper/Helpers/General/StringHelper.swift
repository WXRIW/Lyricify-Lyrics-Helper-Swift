import Foundation

public enum StringHelper {
    public static func isSame(_ lhs: String?, _ rhs: String?) -> Bool { (lhs ?? "").utf16.elementsEqual((rhs ?? "").utf16) }
    public static func isSameWhiteSpace(_ lhs: String?, _ rhs: String?) -> Bool {
        isSame(lhs, rhs) || trimmed(lhs ?? "").isEmpty && trimmed(rhs ?? "").isEmpty
    }
    public static func isSameTrim(_ lhs: String?, _ rhs: String?) -> Bool { trimmed(lhs ?? "").utf16.elementsEqual(trimmed(rhs ?? "").utf16) }
    public static func computeTextSame(_ lhs: String, _ rhs: String, isCase: Bool = false) -> Double {
        let a = Array((isCase ? lhs : lhs.lowercased()).utf16), b = Array((isCase ? rhs : rhs.lowercased()).utf16)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        var previous = [Int](repeating: 0, count: b.count + 1)
        for char in a {
            var row = [Int](repeating: 0, count: b.count + 1)
            for index in b.indices { row[index + 1] = char == b[index] ? previous[index] + 1 : max(previous[index + 1], row[index]) }
            previous = row
        }
        return (Double(previous[b.count]) / Double(max(a.count, b.count)) * 10_000).rounded(.toNearestOrEven) / 100
    }
    public static func removeDuoSpaces(_ text: String) -> String { replaceRepeated(text, from: "  ", to: " ") }
    public static func removeTripleSpaces(_ text: String) -> String { replaceRepeated(text, from: "   ", to: "  ") }
    public static func fixCommaAfterSpace(_ text: String) -> String { removeDuoSpaces(text.replacingOccurrences(of: ",", with: ", ")) }
    public static func removeDuoBackslashN(_ text: String) -> String { replaceRepeated(text, from: "\n\n", to: "\n") }
    public static func removeBackslashR(_ text: String) -> String { text.replacingOccurrences(of: "\r", with: "") }
    public static func formatTimeMsToTimestampString(_ time: Int, millisecond: Bool = true) -> String {
        // Upstream accepts float; integer timestamps are rounded to Float32 at
        // the call boundary before truncation and formatting.
        formatTimeMsToTimestampString(Float(time), millisecond: millisecond)
    }
    public static func formatTimeMsToTimestampString(_ time: Float, millisecond: Bool = true) -> String {
        guard time.isFinite, time >= 0, time < Float(Int.max) else { return "0:00" }
        let value = Int(time)
        return millisecond ? String(format: "%02d:%02d.%03d", value / 60_000, value / 1000 % 60, value % 1000)
            : String(format: "%d:%02d", value / 60_000, value / 1000 % 60)
    }
    /// Keeps the upstream helper's numeric semantics (fraction digits are
    /// milliseconds, not a decimal fraction; colon seconds without a dot are
    /// omitted). Format-specific parsers use their own timestamp parser.
    public static func getMillisecondsFromString(_ time: String) -> Int? {
        func number(_ value: String) -> Int64? { Int64(trimmed(value)) }
        func seconds(_ value: String) -> Int64? {
            let parts = value.components(separatedBy: ".")
            guard parts.count == 2, let a = number(parts[0]), let b = number(parts[1]) else { return nil }
            let (v, overflow) = a.multipliedReportingOverflow(by: 1000)
            let (sum, overflow2) = v.addingReportingOverflow(b)
            return overflow || overflow2 ? nil : sum
        }
        let parts = time.components(separatedBy: ":")
        let value: Int64?
        if parts.count == 1 { value = time.contains(".") ? seconds(time) : number(time) }
        else if parts.count == 2 || parts.count == 3 {
            guard let first = number(parts[0]), first >= -596_523, first <= 596_523 else { return nil }
            var total = first * (parts.count == 2 ? 60_000 : 3_600_000)
            if parts.count == 3 {
                guard let minutes = number(parts[1]), minutes >= -35_791_394, minutes <= 35_791_394 else { return nil }; total += minutes * 60_000
            }
            if parts.last!.contains(".") {
                guard let last = seconds(parts.last!) else { return nil }
                let (sum, overflow) = total.addingReportingOverflow(last)
                guard !overflow else { return nil }; total = sum
            }
            value = total
        } else { value = 0 }
        guard let value, value >= Int64(Int32.min), value <= Int64(Int32.max) else { return nil }; return Int(value)
    }
    public static func toUpperFirst(_ text: String, start: Int = 0) -> String {
        let string = text as NSString
        guard start >= 0, start < string.length else { return text }
        // C# char.ToUpper changes one UTF-16 code unit and does not expand ß to SS.
        let range = NSRange(location: start, length: 1)
        let unit = string.character(at: start)
        guard let scalar = Unicode.Scalar(unit) else { return text }
        let upper = String(scalar).uppercased()
        guard upper.utf16.count == 1 else { return text }
        return string.replacingCharacters(in: range, with: upper)
    }
    public static func between(_ text: String, start: String, end: String) -> String? {
        guard let first = text.range(of: start) else { return nil }
        let tail = text[first.upperBound...]
        return tail.range(of: end).map { String(tail[..<$0.lowerBound]) } ?? String(tail)
    }
    public static func reverse(_ text: String) -> String { String(text.reversed()) }
    public static func remove(_ text: String, substring: String) -> String { text.replacingOccurrences(of: substring, with: "") }
    public static func removeControlChars(_ text: String, excluding: Set<Unicode.Scalar> = []) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) || excluding.contains($0) }))
    }
    public static func fixIWords(_ text: String) -> String {
        [(" i ", " I "), ("i'd ", "I'd "), ("i'm", "I'm"), ("i'll", "I'll"), ("i've", "I've")].reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
    public static func removeFrontBackBrackets(_ text: String) -> String {
        var result = trimmed(text)
        if result.first == "(" || result.first == "（" { result.removeFirst() }
        if result.last == ")" || result.last == "）" { result.removeLast() }
        return trimmed(result)
    }
    public static func canStartNewLine(_ text: String) -> Bool { [" ", ",", "/"].contains { text.hasSuffix($0) } }
    public static func contains(_ text: String, list: [String]) -> Bool { list.contains { text.contains($0) } }
    public static func isNumber(_ text: String) -> Bool {
        // .NET's UTF-16 regex ^\d+$ permits a single final LF and does not
        // treat a surrogate pair as one decimal digit.
        let value = text.hasSuffix("\n") ? text.dropLast() : text[...]
        return !value.isEmpty && value.unicodeScalars.allSatisfy { $0.value <= 0xffff && CharacterSet.decimalDigits.contains($0) }
    }
    public static func hasCJK(_ text: String, includeColon: Bool = false) -> Bool {
        if includeColon && text.contains("：") { return true }
        let clean = text.unicodeScalars.filter { !symbols.contains($0) }
        if clean.contains(where: isChinese) { return true }
        guard let first = clean.first else { return false }
        return (0x0800...0x4e00).contains(first.value) || (0xac00...0xd7ff).contains(first.value)
    }
    public static func isCJK(_ text: String, includeColon: Bool = false) -> Bool {
        includeColon && text == "：" || text.unicodeScalars.contains(where: isChinese)
    }
    public static func optimizeCJK(_ text: String) -> String {
        var result = "", previousCJK = false, previousSymbol = false
        for scalar in text.unicodeScalars {
            let cjk = isChinese(scalar), symbol = symbols.contains(scalar)
            if cjk != previousCJK && !symbol && !previousSymbol { result += " " }
            result.unicodeScalars.append(scalar); previousCJK = cjk; previousSymbol = symbol
        }
        return trimmed(result.replacingOccurrences(of: "  ", with: " "))
    }
    public static func isChinese(_ scalar: Unicode.Scalar) -> Bool { (0x4e00...0x9fff).contains(scalar.value) }
    public static func hasChinese(_ text: String?) -> Bool { text?.unicodeScalars.contains(where: isChinese) ?? false }
    public static func chinesePercentage(_ text: String) -> Double {
        let units = Array(text.utf16), count = units.filter { (0x4e00...0x9fff).contains($0) }.count
        let denominator = units.filter { ![10, 13, 9].contains($0) }.count
        return denominator > 0 ? Double(count) / Double(denominator) : 0
    }
    public static func traditionalChineseConfidence(_ text: String) -> Double {
        let original = Array(text.utf16), simplified = Array(ChineseHelper.toSC(text).utf16)
        var changed = 0, total = 0
        for (left, right) in zip(original, simplified) where (0x4e00...0x9fff).contains(left) { total += 1; if left != right { changed += 1 } }
        return total == 0 ? .nan : Double(changed) / Double(total)
    }
    private static let emojiRegex = try? NSRegularExpression(pattern: StringHelperTables.emojiPattern)
    public static func isEmoji(_ character: Character, full: Bool = true) -> Bool {
        if full { return containsEmoji(String(character)) }
        guard let value = character.unicodeScalars.first?.value else { return false }
        return (0x1f600...0x1f64f).contains(value) || (0x1f300...0x1f5ff).contains(value) || (0x1f680...0x1f6ff).contains(value) || (0x2600...0x26ff).contains(value) || (0x2700...0x27bf).contains(value) || value == 0x2b50 || value == 0x2b55
    }
    public static func containsEmoji(_ text: String, full: Bool = true) -> Bool {
        emojiRegex?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
    static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private static let symbols = CharacterSet(charactersIn: "`~!@#$%^&*()+=|{}':;',[].<>/?~！@#￥%……&*（）——+|{}《》【】‘；：\"”“’。，、？")
    private static func replaceRepeated(_ text: String, from: String, to: String) -> String {
        var result = text
        while (result as NSString).range(of: from, options: .literal).location != NSNotFound { result = result.replacingOccurrences(of: from, with: to) }
        return result
    }
}

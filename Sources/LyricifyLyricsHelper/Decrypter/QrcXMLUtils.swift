import Foundation

/// QQ's legacy payload includes malformed self-closing metadata and unescaped
/// attribute content. Repair is scoped to this wire format, never general TTML.
public enum QrcXMLUtils {
    public static func create(_ input: String) throws -> LyricsXMLNode {
        try ParseUtilities.check(input)
        var content = input.trimmingCharacters(in: .whitespacesAndNewlines)
        content = content.replacingOccurrences(of: #"<[^<>\s=]+\s*=\s*[^<>]*/>"#, with: "", options: .regularExpression)
        content = content.replacingOccurrences(of: #"&(?![a-zA-Z]{2,6};|#[0-9]{2,4};)"#, with: "&amp;", options: .regularExpression)
        let pattern = #"(\s+[\w:.-]+\s*=\s*\")(([^\"]*)((\")((?!\s+[\w:.-]+\s*=\s*\"|\s*(?:/?|\?)>))[^\"]*)*)\""#
        let repaired = NSMutableString(string: content)
        for match in ParseUtilities.matches(pattern, content).reversed() {
            let raw = ParseUtilities.capture(match, 2, content)
            let encoded = raw.replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;")
            repaired.replaceCharacters(in: match.range(at: 2), with: encoded)
        }
        if let parsed = try? LyricsXMLTree.parse(preserveAttributeWhitespace(repaired as String)) { return parsed }
        return try LyricsXMLTree.parse(preserveAttributeWhitespace(content))
    }
    public static func recursionFindElement(_ node: LyricsXMLNode, mapping: [String: String]) -> [String: LyricsXMLNode] {
        var result: [String: LyricsXMLNode] = [:]
        for child in node.descendants { if let key = mapping[child.qualifiedName] { result[key] = child } }
        return result
    }
    private static func preserveAttributeWhitespace(_ text: String) -> String {
        let result = NSMutableString(string: text)
        // Foundation's attribute-whitespace workaround must not encode lyric
        // text inside CDATA; .NET XmlDocument leaves that text literal.
        let cdata = ParseUtilities.matches(#"(?s)<!\[CDATA\[.*?\]\]>"#, text).map(\.range)
        for match in ParseUtilities.matches(#"(?s)\s[\w:.-]+\s*=\s*\"([^\"]*)\""#, text).reversed() {
            guard !cdata.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) else { continue }
            let value = ParseUtilities.capture(match, 1, text).replacingOccurrences(of: "\r", with: "&#13;").replacingOccurrences(of: "\n", with: "&#10;").replacingOccurrences(of: "\t", with: "&#9;")
            result.replaceCharacters(in: match.range(at: 1), with: value)
        }
        return result as String
    }
}

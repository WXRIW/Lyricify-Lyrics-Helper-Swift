import Foundation

public enum ChineseHelper {
    /// Apple's ICU conversion is the platform substitute for the upstream
    /// Microsoft converter. The default toSC/toTC path uses the exact upstream
    /// character tables below and is independent of platform dictionaries.
    public static func s2t(_ text: String?) -> String {
        (text ?? "").applyingTransform(StringTransform("Simplified-Traditional"), reverse: false) ?? text ?? ""
    }
    public static func t2s(_ text: String?) -> String {
        (text ?? "").applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? text ?? ""
    }
    public static func toTC(_ text: String?, force: Bool = false) -> String {
        ChineseConverter.convertToTraditionalChinese(force ? s2t(text) : text)
    }
    public static func toSC(_ text: String?, force: Bool = false) -> String {
        var value = force ? t2s(text) : text ?? ""
        if force { for pair in [("藉", "借"), ("咀", "嘴"), ("昇", "升"), ("髒", "脏")] { value = value.replacingOccurrences(of: pair.0, with: pair.1) } }
        return ChineseConverter.convertToSimplifiedChinese(value)
    }
}
public enum ChineseConverter {
    private static let simplifiedToTraditional = table(StringHelperTables.simplified, StringHelperTables.traditional)
    private static let traditionalToSimplified = table(StringHelperTables.traditional, StringHelperTables.simplified)
    private static func table(_ source: String, _ destination: String) -> [Character: Character] {
        var result: [Character: Character] = [:]
        for (left, right) in zip(source, destination) where result[left] == nil { result[left] = right }
        return result
    }
    private static func convert(_ text: String?, using table: [Character: Character]) -> String {
        String((text ?? "").map { $0.utf16.count == 1 ? table[$0] ?? $0 : $0 })
    }
    public static func convertToSimplifiedChinese(_ text: String?) -> String { convert(text, using: traditionalToSimplified) }
    public static func convertToTraditionalChinese(_ text: String?) -> String { convert(text, using: simplifiedToTraditional) }
}

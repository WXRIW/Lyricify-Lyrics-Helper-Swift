import Foundation

/// An insertion-ordered language map. Lookup is ordinal ASCII case-insensitive,
/// while the first spelling of a language tag is retained for serialization.
public struct Pronunciations: Codable, Hashable, Sendable, ExpressibleByDictionaryLiteral, Sequence {
    public struct Entry: Codable, Hashable, Sendable {
        public var language: String
        public var values: [String]
        public init(language: String, values: [String]) { self.language = language; self.values = values }
    }
    public private(set) var entries: [Entry]
    public init() { entries = [] }
    public init(_ entries: [Entry]) {
        self.entries = []
        for entry in entries { self[entry.language] = entry.values }
    }
    public init(dictionaryLiteral elements: (String, [String])...) {
        self.init(elements.map { Entry(language: $0.0, values: $0.1) })
    }
    private func index(_ language: String) -> Int? {
        entries.firstIndex { $0.language.caseInsensitiveCompare(language) == .orderedSame }
    }
    public subscript(_ language: String) -> [String]? {
        get { index(language).map { entries[$0].values } }
        set {
            if let i = index(language) {
                if let newValue { entries[i].values = newValue } else { entries.remove(at: i) }
            } else if let newValue { entries.append(Entry(language: language, values: newValue)) }
        }
    }
    public var count: Int { entries.count }
    public var isEmpty: Bool { entries.isEmpty }
    public var keys: [String] { entries.map(\.language) }
    public var values: [[String]] { entries.map(\.values) }
    public mutating func append(_ values: [String], for language: String) {
        self[language] = (self[language] ?? []) + values
    }
    public mutating func removeAll() { entries.removeAll() }
    public func makeIterator() -> IndexingIterator<[Entry]> { entries.makeIterator() }
    /// An ordered array is deliberate: JSON objects do not define language order.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(try container.decode([Entry].self))
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer(); try container.encode(entries)
    }
}

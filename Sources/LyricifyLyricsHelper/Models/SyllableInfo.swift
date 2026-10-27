import Foundation

public protocol ISyllableInfo: Sendable {
    var text: String { get }
    var startTime: Int { get }
    var endTime: Int { get }
}
public extension ISyllableInfo { var duration: Int { CanonicalTimeArithmetic.subtract(endTime, startTime) } }

public struct SyllableInfo: Codable, Hashable, Sendable, ISyllableInfo {
    public var text: String
    public var startTime: Int
    public var endTime: Int
    public var pronunciations: Pronunciations
    public init(text: String = "", startTime: Int = 0, endTime: Int = 0, pronunciations: Pronunciations = [:]) {
        self.text = text; self.startTime = startTime; self.endTime = endTime; self.pronunciations = pronunciations
    }
}

/// Derived values are computed, so mutations cannot leave the C# model's cached
/// Text/StartTime/EndTime stale. Empty groups have empty text and zero bounds.
public struct FullSyllableInfo: Codable, Hashable, Sendable, ISyllableInfo {
    public var subItems: [SyllableInfo]
    public var groupPronunciations: Pronunciations
    public init(subItems: [SyllableInfo] = [], groupPronunciations: Pronunciations = [:]) {
        self.subItems = subItems; self.groupPronunciations = groupPronunciations
    }
    public var text: String { subItems.map(\.text).joined() }
    public var startTime: Int { subItems.first?.startTime ?? 0 }
    public var endTime: Int { subItems.last?.endTime ?? 0 }
    public var pronunciations: Pronunciations {
        PronunciationHelper.aggregate(subItems.map(Syllable.syllable), overrides: groupPronunciations)
    }
    public mutating func refreshProperties() { /* Value semantics need no cached-property invalidation. */ }
}

public enum Syllable: Codable, Hashable, Sendable, ISyllableInfo {
    case syllable(SyllableInfo), full(FullSyllableInfo)
    public var text: String {
        get { switch self { case .syllable(let item): return item.text; case .full(let item): return item.text } }
        set {
            switch self {
            case .syllable(var item): item.text = newValue; self = .syllable(item)
            case .full(let item): self = .syllable(SyllableInfo(text: newValue, startTime: item.startTime, endTime: item.endTime, pronunciations: item.pronunciations))
            }
        }
    }
    public var startTime: Int {
        get { switch self { case .syllable(let item): return item.startTime; case .full(let item): return item.startTime } }
        set { switch self {
        case .syllable(var item): item.startTime = newValue; self = .syllable(item)
        case .full(var item): if !item.subItems.isEmpty { item.subItems[0].startTime = newValue }; self = .full(item)
        } }
    }
    public var endTime: Int {
        get { switch self { case .syllable(let item): return item.endTime; case .full(let item): return item.endTime } }
        set { switch self {
        case .syllable(var item): item.endTime = newValue; self = .syllable(item)
        case .full(var item): if !item.subItems.isEmpty { item.subItems[item.subItems.count - 1].endTime = newValue }; self = .full(item)
        } }
    }
    public var pronunciations: Pronunciations {
        get { switch self { case .syllable(let item): return item.pronunciations; case .full(let item): return item.pronunciations } }
        set { switch self {
        case .syllable(var item): item.pronunciations = newValue; self = .syllable(item)
        case .full(var item): item.groupPronunciations = newValue; self = .full(item)
        } }
    }
    public var leaves: [SyllableInfo] { switch self { case .syllable(let item): return [item]; case .full(let item): return item.subItems } }
    public func mapTimes(_ transform: (Int) -> Int) -> Syllable {
        var result = self
        switch result {
        case .syllable(var item): item.startTime = transform(item.startTime); item.endTime = transform(item.endTime); result = .syllable(item)
        case .full(var item): item.subItems = item.subItems.map { source in var leaf = source; leaf.startTime = transform(leaf.startTime); leaf.endTime = transform(leaf.endTime); return leaf }; result = .full(item)
        }
        return result
    }
    public func mapText(_ transform: (String) -> String) -> Syllable {
        switch self {
        case .syllable(var item): item.text = transform(item.text); return .syllable(item)
        case .full(var item): item.subItems = item.subItems.map { source in var leaf = source; leaf.text = transform(leaf.text); return leaf }; return .full(item)
        }
    }
}

public enum SyllableHelper {
    public static func getTextFromSyllableList<S: ISyllableInfo>(_ syllables: [S]) -> String { syllables.map(\.text).joined() }
}

import Foundation

public protocol ILineInfo: Sendable {
    var text: String { get }
    var startTime: Int? { get }
    var endTime: Int? { get }
    var alignment: LyricsAlignment { get }
    var subLine: Line? { get }
}
public protocol IFullLineInfo: ILineInfo {
    var translations: [String: String] { get set }
    var pronunciation: String? { get set }
}
public extension ILineInfo {
    var lyricsAlignment: LyricsAlignment { alignment }
    var duration: Int? { guard let startTime, let endTime else { return nil }; return CanonicalTimeArithmetic.subtract(endTime, startTime) }
    var startTimeWithSubLine: Int? {
        [startTime, subLine?.startTime].compactMap { $0 }.min()
    }
    var endTimeWithSubLine: Int? {
        [endTime, subLine?.endTime].compactMap { $0 }.max()
    }
    var durationWithSubLine: Int? {
        guard let start = startTimeWithSubLine, let end = endTimeWithSubLine else { return nil }; return CanonicalTimeArithmetic.subtract(end, start)
    }
    var fullText: String {
        guard let subLine else { return text }
        let secondary = StringHelper.removeFrontBackBrackets(subLine.text)
        let primary = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let subStart = subLine.startTime, let startTime, subStart < startTime { return "(\(secondary)) \(primary)" }
        return "\(primary) (\(secondary))"
    }
    func compare(to other: some ILineInfo) -> ComparisonResult {
        guard let startTime, let otherTime = other.startTime, startTime != otherTime else { return .orderedSame }
        return startTime < otherTime ? .orderedAscending : .orderedDescending
    }
}
public extension IFullLineInfo {
    var chineseTranslation: String? {
        get { translations["zh"] }
        set { translations["zh"] = newValue.flatMap { $0.isEmpty ? nil : $0 } }
    }
}

public struct LineInfo: Codable, Hashable, Sendable, ILineInfo {
    public var text: String
    public var startTime: Int?
    public var endTime: Int?
    public var alignment: LyricsAlignment
    public var subLine: Line?
    public init(text: String = "", startTime: Int? = nil, endTime: Int? = nil, alignment: LyricsAlignment = .unspecified, subLine: Line? = nil) {
        self.text = text; self.startTime = startTime; self.endTime = endTime; self.alignment = alignment; self.subLine = subLine
    }
}
public struct SyllableLineInfo: Codable, Hashable, Sendable, ILineInfo {
    public var syllables: [Syllable]
    public var alignment: LyricsAlignment
    public var subLine: Line?
    public init(syllables: [Syllable] = [], alignment: LyricsAlignment = .unspecified, subLine: Line? = nil) {
        self.syllables = syllables; self.alignment = alignment; self.subLine = subLine
    }
    public var text: String { syllables.map(\.text).joined() }
    public var startTime: Int? { syllables.first?.startTime }
    public var endTime: Int? { syllables.last?.endTime }
    public var isSyllable: Bool { !syllables.isEmpty }
    public mutating func refreshProperties() { }
}
public struct FullLineInfo: Codable, Hashable, Sendable, IFullLineInfo {
    public var line: LineInfo
    public var translations: [String: String]
    public var pronunciationOverride: String?
    public var pronunciationLanguage: String?
    public var pronunciations: Pronunciations
    public init(line: LineInfo = .init(), translations: [String: String] = [:], pronunciation: String? = nil, pronunciationLanguage: String? = nil, pronunciations: Pronunciations = [:]) {
        self.line = line; self.translations = translations; self.pronunciationOverride = pronunciation
        self.pronunciationLanguage = pronunciationLanguage; self.pronunciations = pronunciations
    }
    public init(text: String, startTime: Int? = nil, endTime: Int? = nil, alignment: LyricsAlignment = .unspecified, subLine: Line? = nil, translations: [String: String] = [:], pronunciation: String? = nil, pronunciations: Pronunciations = [:]) {
        self.init(line: LineInfo(text: text, startTime: startTime, endTime: endTime, alignment: alignment, subLine: subLine), translations: translations, pronunciation: pronunciation, pronunciations: pronunciations)
    }
    public var text: String { get { line.text } set { line.text = newValue } }
    public var startTime: Int? { get { line.startTime } set { line.startTime = newValue } }
    public var endTime: Int? { get { line.endTime } set { line.endTime = newValue } }
    public var alignment: LyricsAlignment { get { line.alignment } set { line.alignment = newValue } }
    public var subLine: Line? { get { line.subLine } set { line.subLine = newValue } }
    public var pronunciation: String? {
        get { pronunciationOverride ?? PronunciationHelper.getDefaultPronunciation(pronunciations, language: pronunciationLanguage) }
        set { pronunciationOverride = newValue }
    }
}
public struct FullSyllableLineInfo: Codable, Hashable, Sendable, IFullLineInfo {
    public var line: SyllableLineInfo
    public var translations: [String: String]
    public var pronunciationOverride: String?
    public var pronunciationLanguage: String?
    public var unassignedPronunciations: Pronunciations
    public init(line: SyllableLineInfo = .init(), translations: [String: String] = [:], pronunciation: String? = nil, pronunciationLanguage: String? = nil, unassignedPronunciations: Pronunciations = [:]) {
        self.line = line; self.translations = translations; self.pronunciationOverride = pronunciation
        self.pronunciationLanguage = pronunciationLanguage; self.unassignedPronunciations = unassignedPronunciations
    }
    public init(syllables: [Syllable], alignment: LyricsAlignment = .unspecified, subLine: Line? = nil, translations: [String: String] = [:], pronunciation: String? = nil, unassignedPronunciations: Pronunciations = [:]) {
        self.init(line: SyllableLineInfo(syllables: syllables, alignment: alignment, subLine: subLine), translations: translations, pronunciation: pronunciation, unassignedPronunciations: unassignedPronunciations)
    }
    public var syllables: [Syllable] { get { line.syllables } set { line.syllables = newValue } }
    public var text: String { line.text }
    public var startTime: Int? { line.startTime }
    public var endTime: Int? { line.endTime }
    public var isSyllable: Bool { line.isSyllable }
    public var alignment: LyricsAlignment { get { line.alignment } set { line.alignment = newValue } }
    public var subLine: Line? { get { line.subLine } set { line.subLine = newValue } }
    public var pronunciations: Pronunciations { PronunciationHelper.aggregate(syllables, overrides: unassignedPronunciations) }
    public var pronunciation: String? {
        get { pronunciationOverride ?? PronunciationHelper.getDefaultPronunciation(pronunciations, language: pronunciationLanguage) }
        set { pronunciationOverride = newValue }
    }
    public mutating func refreshProperties() { }
}

public indirect enum Line: Codable, Hashable, Sendable, IFullLineInfo {
    case line(LineInfo), syllable(SyllableLineInfo), fullLine(FullLineInfo), fullSyllable(FullSyllableLineInfo)
    public var text: String {
        get { switch self { case .line(let item): return item.text; case .syllable(let item): return item.text; case .fullLine(let item): return item.text; case .fullSyllable(let item): return item.text } }
        // Whole-line text replacement removes word timing. Use mapText to edit
        // individual lyric units while retaining their grouping and times.
        set { var plain = asLineInfo; plain.text = newValue; self = isFull ? .fullLine(FullLineInfo(line: plain, translations: translations, pronunciation: pronunciationOverride, pronunciationLanguage: pronunciationLanguage, pronunciations: pronunciations)) : .line(plain) }
    }
    public var startTime: Int? {
        get { switch self { case .line(let item): return item.startTime; case .syllable(let item): return item.startTime; case .fullLine(let item): return item.startTime; case .fullSyllable(let item): return item.startTime } }
        set { switch self {
        case .line(var item): item.startTime = newValue; self = .line(item)
        case .fullLine(var item): item.startTime = newValue; self = .fullLine(item)
        case .syllable(var item): if let newValue, !item.syllables.isEmpty { item.syllables[0].startTime = newValue }; self = .syllable(item)
        case .fullSyllable(var item): if let newValue, !item.syllables.isEmpty { item.syllables[0].startTime = newValue }; self = .fullSyllable(item)
        } }
    }
    public var endTime: Int? {
        get { switch self { case .line(let item): return item.endTime; case .syllable(let item): return item.endTime; case .fullLine(let item): return item.endTime; case .fullSyllable(let item): return item.endTime } }
        set { switch self {
        case .line(var item): item.endTime = newValue; self = .line(item)
        case .fullLine(var item): item.endTime = newValue; self = .fullLine(item)
        case .syllable(var item): if let newValue, !item.syllables.isEmpty { item.syllables[item.syllables.count - 1].endTime = newValue }; self = .syllable(item)
        case .fullSyllable(var item): if let newValue, !item.syllables.isEmpty { item.syllables[item.syllables.count - 1].endTime = newValue }; self = .fullSyllable(item)
        } }
    }
    public var alignment: LyricsAlignment {
        get { switch self { case .line(let item): return item.alignment; case .syllable(let item): return item.alignment; case .fullLine(let item): return item.alignment; case .fullSyllable(let item): return item.alignment } }
        set { switch self {
        case .line(var item): item.alignment = newValue; self = .line(item)
        case .syllable(var item): item.alignment = newValue; self = .syllable(item)
        case .fullLine(var item): item.alignment = newValue; self = .fullLine(item)
        case .fullSyllable(var item): item.alignment = newValue; self = .fullSyllable(item)
        } }
    }
    public var lyricsAlignment: LyricsAlignment { get { alignment } set { alignment = newValue } }
    public var subLine: Line? {
        get { switch self { case .line(let item): return item.subLine; case .syllable(let item): return item.subLine; case .fullLine(let item): return item.subLine; case .fullSyllable(let item): return item.subLine } }
        set { switch self {
        case .line(var item): item.subLine = newValue; self = .line(item)
        case .syllable(var item): item.subLine = newValue; self = .syllable(item)
        case .fullLine(var item): item.subLine = newValue; self = .fullLine(item)
        case .fullSyllable(var item): item.subLine = newValue; self = .fullSyllable(item)
        } }
    }
    public var isSyllable: Bool { switch self { case .syllable, .fullSyllable: return true; default: return false } }
    public var isFull: Bool { switch self { case .fullLine, .fullSyllable: return true; default: return false } }
    public var syllables: [Syllable] {
        get { switch self { case .syllable(let item): return item.syllables; case .fullSyllable(let item): return item.syllables; default: return [] } }
        set { switch self {
        case .syllable(var item): item.syllables = newValue; self = .syllable(item)
        case .fullSyllable(var item): item.syllables = newValue; self = .fullSyllable(item)
        case .line(let item): self = .syllable(SyllableLineInfo(syllables: newValue, alignment: item.alignment, subLine: item.subLine))
        case .fullLine(let item): self = .fullSyllable(FullSyllableLineInfo(syllables: newValue, alignment: item.alignment, subLine: item.subLine, translations: item.translations, pronunciation: item.pronunciationOverride, unassignedPronunciations: item.pronunciations)); pronunciationLanguage = item.pronunciationLanguage
        } }
    }
    public var translations: [String: String] {
        get { switch self { case .fullLine(let item): return item.translations; case .fullSyllable(let item): return item.translations; default: return [:] } }
        set { switch self {
        case .fullLine(var item): item.translations = newValue; self = .fullLine(item)
        case .fullSyllable(var item): item.translations = newValue; self = .fullSyllable(item)
        case .line(let item): self = .fullLine(FullLineInfo(line: item, translations: newValue))
        case .syllable(let item): self = .fullSyllable(FullSyllableLineInfo(line: item, translations: newValue))
        } }
    }
    public var pronunciations: Pronunciations {
        get { switch self { case .line: return [:]; case .syllable(let item): return PronunciationHelper.aggregate(item.syllables); case .fullLine(let item): return item.pronunciations; case .fullSyllable(let item): return item.pronunciations } }
        set { switch self {
        case .line(let item): self = .fullLine(FullLineInfo(line: item, pronunciations: newValue))
        case .syllable(let item): self = .fullSyllable(FullSyllableLineInfo(line: item, unassignedPronunciations: newValue))
        case .fullLine(var item): item.pronunciations = newValue; self = .fullLine(item)
        case .fullSyllable(var item): item.unassignedPronunciations = newValue; self = .fullSyllable(item)
        } }
    }
    public var pronunciationOverride: String? {
        get { switch self { case .fullLine(let item): return item.pronunciationOverride; case .fullSyllable(let item): return item.pronunciationOverride; default: return nil } }
        set { if !isFull { translations = [:] }; switch self {
        case .fullLine(var item): item.pronunciationOverride = newValue; self = .fullLine(item)
        case .fullSyllable(var item): item.pronunciationOverride = newValue; self = .fullSyllable(item)
        default: break
        } }
    }
    public var pronunciationLanguage: String? {
        get { switch self { case .fullLine(let item): return item.pronunciationLanguage; case .fullSyllable(let item): return item.pronunciationLanguage; default: return nil } }
        set { if !isFull { translations = [:] }; switch self {
        case .fullLine(var item): item.pronunciationLanguage = newValue; self = .fullLine(item)
        case .fullSyllable(var item): item.pronunciationLanguage = newValue; self = .fullSyllable(item)
        default: break
        } }
    }
    public var pronunciation: String? {
        get { pronunciationOverride ?? PronunciationHelper.getDefaultPronunciation(pronunciations, language: pronunciationLanguage) }
        set { pronunciationOverride = newValue }
    }
    public var asLineInfo: LineInfo { LineInfo(text: text, startTime: startTime, endTime: endTime, alignment: alignment, subLine: subLine) }
    public var asSyllableLineInfo: SyllableLineInfo? { isSyllable ? SyllableLineInfo(syllables: syllables, alignment: alignment, subLine: subLine) : nil }
    public func mapTimes(recursive: Bool = true, _ transform: (Int) -> Int) -> Line {
        var result = self
        if isSyllable { result.syllables = syllables.map { $0.mapTimes(transform) } }
        else { result.startTime = startTime.map(transform); result.endTime = endTime.map(transform) }
        if recursive { result.subLine = subLine?.mapTimes(recursive: true, transform) }
        return result
    }
    public func mapText(recursive: Bool = true, _ transform: (String) -> String) -> Line {
        var result = self
        if isSyllable { result.syllables = syllables.map { $0.mapText(transform) } }
        else { result.text = transform(text) }
        if recursive { result.subLine = subLine?.mapText(recursive: true, transform) }
        return result
    }
}

// Source-preserving extension, independent of application cache and rendering.
import Foundation

public enum SourceProvider: String, Codable, Hashable, Sendable { case imported, spotify, musixmatch, appleMusic }
public enum SourceLyricsFormat: String, Codable, CaseIterable, Sendable { case auto, lrc, lyl, lys, qrc, krc, yrc, ttml, spotify, musixmatch, plainText }

public struct SourceUTF16Range: Codable, Hashable, Sendable {
    public var location: Int
    public var length: Int
    public var nsRange: NSRange { NSRange(location: location, length: length) }
    public init(location: Int, length: Int) { self.location = location; self.length = length }
}
public struct SourceTimedSyllable: Codable, Hashable, Sendable {
    public var text: String
    public var range: SourceUTF16Range
    public var start: TimeInterval
    public var end: TimeInterval
    public init(text: String, range: SourceUTF16Range, start: TimeInterval, end: TimeInterval) { self.text = text; self.range = range; self.start = start; self.end = end }
}
public struct SourceTimedWord: Codable, Hashable, Sendable {
    public var text: String
    public var range: SourceUTF16Range
    public var start: TimeInterval
    public var end: TimeInterval
    public var syllables: [SourceTimedSyllable]
    /// Original lyric range for a locally generated pronunciation word.
    /// Provider words and native pronunciation tracks leave this absent.
    public var sourceRange: SourceUTF16Range?
    public init(text: String, range: SourceUTF16Range, start: TimeInterval, end: TimeInterval, syllables: [SourceTimedSyllable] = [], sourceRange: SourceUTF16Range? = nil) {
        self.text = text; self.range = range; self.start = start; self.end = end; self.syllables = syllables; self.sourceRange = sourceRange
    }
}
public enum SourceAlignment: String, Codable, Sendable { case leading, trailing }
/// A provider boundary follows its original row through sorting and normalization.
public enum SourceRowBoundary: String, Codable, Sendable { case title, ending }
public struct SourceLine: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var text: String
    public var translation: String?
    /// Legacy storage retained for existing provider sidecars and cached files.
    public var romanization: String?
    public var pronunciation: String? {
        get { romanization }
        set { romanization = newValue }
    }
    /// Source pronunciation timings use ranges in the pronunciation string,
    /// independently of the original lyric's UTF-16 ranges.
    public var pronunciationWords: [SourceTimedWord]
    public var languageCode: String?
    public var start: TimeInterval
    public var end: TimeInterval
    public var words: [SourceTimedWord]
    public var alignment: SourceAlignment
    public var backgroundVocals: [SourceLine]
    public var isMetadata: Bool
    public var providerBoundary: SourceRowBoundary?
    public init(id: String = UUID().uuidString, text: String, translation: String? = nil, romanization: String? = nil, pronunciation: String? = nil, pronunciationWords: [SourceTimedWord] = [], start: TimeInterval, end: TimeInterval, words: [SourceTimedWord] = [], alignment: SourceAlignment = .leading, backgroundVocals: [SourceLine] = [], isMetadata: Bool = false, languageCode: String? = nil) {
        self.id = id; self.text = text; self.translation = translation; self.romanization = pronunciation ?? romanization; self.start = start; self.end = end; self.words = words; self.alignment = alignment; self.backgroundVocals = backgroundVocals; self.isMetadata = isMetadata; self.languageCode = languageCode
        self.pronunciationWords = pronunciationWords
    }
    private enum CodingKeys: String, CodingKey {
        case id, text, translation, pronunciation, pronunciationWords, romanization, languageCode, start, end, words, alignment, backgroundVocals, isMetadata, providerBoundary
    }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        text = try values.decode(String.self, forKey: .text)
        translation = try values.decodeIfPresent(String.self, forKey: .translation)
        romanization = try values.decodeIfPresent(String.self, forKey: .pronunciation)
            ?? values.decodeIfPresent(String.self, forKey: .romanization)
        pronunciationWords = try values.decodeIfPresent([SourceTimedWord].self, forKey: .pronunciationWords) ?? []
        languageCode = try values.decodeIfPresent(String.self, forKey: .languageCode)
        start = try values.decode(TimeInterval.self, forKey: .start)
        end = try values.decode(TimeInterval.self, forKey: .end)
        words = try values.decode([SourceTimedWord].self, forKey: .words)
        alignment = try values.decode(SourceAlignment.self, forKey: .alignment)
        backgroundVocals = try values.decode([SourceLine].self, forKey: .backgroundVocals)
        isMetadata = try values.decode(Bool.self, forKey: .isMetadata)
        providerBoundary = try values.decodeIfPresent(SourceRowBoundary.self, forKey: .providerBoundary)
    }
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id); try values.encode(text, forKey: .text)
        try values.encodeIfPresent(translation, forKey: .translation)
        try values.encodeIfPresent(pronunciation, forKey: .pronunciation)
        if !pronunciationWords.isEmpty { try values.encode(pronunciationWords, forKey: .pronunciationWords) }
        // Continue writing the compatibility key for previously cached/exported
        // SourceLine consumers. The canonical key wins when both are decoded.
        try values.encodeIfPresent(romanization, forKey: .romanization)
        try values.encodeIfPresent(languageCode, forKey: .languageCode)
        try values.encode(start, forKey: .start); try values.encode(end, forKey: .end)
        try values.encode(words, forKey: .words); try values.encode(alignment, forKey: .alignment)
        try values.encode(backgroundVocals, forKey: .backgroundVocals); try values.encode(isMetadata, forKey: .isMetadata)
        try values.encodeIfPresent(providerBoundary, forKey: .providerBoundary)
    }
}
public struct SourceDocument: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var lines: [SourceLine]
    public var source: SourceProvider
    public var sourceID: String?
    public var title: String?
    public var artist: String?
    public var authors: [String]
    /// Explicit provider counts in the original source rows, bounded to that
    /// source's length. Nil requests inference; zero explicitly disables it.
    /// Consume providerBoundary markers, never reapply these counts after
    /// normalization has sorted rows or removed empty separators.
    public var providerTitleLines: Int?
    public var providerEndingLines: Int?
    /// Participating person-agent count, or explicit two-sided duet metadata.
    public var vocalistCount: Int?
    /// Languages declared by a source TTML pronunciation track. Presence is
    /// authoritative even when that track omits a line or backing vocal.
    /// Optional storage lets older cached documents decode without this key.
    public var nativePronunciationLanguages: [String]?
    public var sourceOffset: TimeInterval
    public var isInstrumental: Bool
    public var isSynced: Bool
    public var hasWordTiming: Bool { lines.contains { !$0.words.isEmpty } }
    public var hasNativePronunciation: Bool {
        if nativePronunciationLanguages != nil { return true }
        // Repository caches were saved before local preparation. An older
        // Apple Music record's supplied readings must remain authoritative.
        guard source == .appleMusic else { return false }
        func containsPronunciation(_ line: SourceLine) -> Bool {
            !(line.pronunciation ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || line.backgroundVocals.contains(where: containsPronunciation)
        }
        return lines.contains(where: containsPronunciation)
    }
    public init(id: String = UUID().uuidString, lines: [SourceLine], source: SourceProvider = .imported, sourceID: String? = nil, title: String? = nil, artist: String? = nil, authors: [String] = [], sourceOffset: TimeInterval = 0, isInstrumental: Bool = false, isSynced: Bool = true, vocalistCount: Int? = nil, nativePronunciationLanguages: [String]? = nil) {
        self.id = id; self.lines = lines; self.source = source; self.sourceID = sourceID; self.title = title; self.artist = artist; self.authors = authors; self.sourceOffset = sourceOffset; self.isInstrumental = isInstrumental; self.isSynced = isSynced; self.vocalistCount = vocalistCount; self.nativePronunciationLanguages = nativePronunciationLanguages
    }
}

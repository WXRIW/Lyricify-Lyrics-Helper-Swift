import Foundation

/// Canonical compatibility data and a source-preserving view have deliberately
/// separate time domains. Positive LRC offsets are consumed in canonical data;
/// source timestamps remain unchanged and carry the declared playback offset.
/// This is an immutable parse snapshot. Copy `lyrics` out for transformations;
/// there is no result-level preparation/offset API that rewrites both views.
public struct LyricsParseResult: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1
    /// Missing version/diagnostics keys decode as the initial legacy schema.
    /// Future schemas are rejected rather than silently dropping new semantics.
    public let schemaVersion: Int
    public let lyrics: LyricsData?
    public let source: SourceDocument
    public let sourceInfo: LyricsSourceInfo
    public let diagnostics: [LyricsParseDiagnostic]
    init(lyrics: LyricsData?, source: SourceDocument, sourceInfo: LyricsSourceInfo, diagnostics: [LyricsParseDiagnostic] = []) {
        schemaVersion = Self.currentSchemaVersion
        self.lyrics = lyrics; self.source = source; self.sourceInfo = sourceInfo; self.diagnostics = diagnostics
    }
    private enum CodingKeys: String, CodingKey { case schemaVersion, lyrics, source, sourceInfo, diagnostics }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try values.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(forKey: .schemaVersion, in: values, debugDescription: "Unsupported LyricsParseResult schema version: \(schemaVersion).")
        }
        lyrics = try values.decodeIfPresent(LyricsData.self, forKey: .lyrics)
        source = try values.decode(SourceDocument.self, forKey: .source)
        sourceInfo = try values.decode(LyricsSourceInfo.self, forKey: .sourceInfo)
        diagnostics = try values.decodeIfPresent([LyricsParseDiagnostic].self, forKey: .diagnostics) ?? []
    }
}

/// Stable machine-readable categories with the original human-readable message.
/// Context is recorded at the decision site, not inferred from message wording.
public struct LyricsParseDiagnostic: Codable, Hashable, Sendable {
    public enum Origin: String, Codable, Sendable { case canonical, source }
    public enum Severity: String, Codable, Sendable { case warning, error }
    public enum Code: String, Codable, Sendable {
        case invalidXML, resourceLimit, nonTTMLRoot
        case unsupportedPronunciationTrack, unsupportedPronunciationEntry, unsupportedPronunciationWrapper
        case unknownLineKey, ambiguousLineKey, duplicatePronunciationEntry
        case invalidPronunciationInterval, unsupportedTimeContainer, unassignedPronunciation
        case missingSourceBackground, ambiguousBackgroundGroups
    }
    public var origin: Origin
    public var severity: Severity
    public var code: Code
    public var message: String
    public var lineKey: String?
    public var language: String?
    public var elementName: String?
    public init(code: Code, message: String, origin: Origin = .canonical, severity: Severity = .warning,
                lineKey: String? = nil, language: String? = nil, elementName: String? = nil) {
        self.origin = origin; self.severity = severity; self.code = code; self.message = message
        self.lineKey = lineKey; self.language = language; self.elementName = elementName
    }
}

public struct LyricsSourceInfo: Codable, Hashable, Sendable {
    public struct OffsetDeclaration: Codable, Hashable, Sendable {
        /// Zero-based source row and absolute UTF-16 range in originalText.
        /// Legacy caches may lack a range and consumption observation.
        public let row: Int
        public let range: SourceUTF16Range?
        public let rawValue: String
        public let milliseconds: Int?
        public let canonicalConsumption: OffsetConsumption
        /// The parser's actual value, including upstream unchecked LRC behavior.
        /// This can differ from the ordinary integer interpretation above.
        public let canonicalMilliseconds: Int?
        init(row: Int, range: SourceUTF16Range?, rawValue: String, milliseconds: Int?, canonicalConsumption: OffsetConsumption, canonicalMilliseconds: Int?) {
            self.row = row; self.range = range; self.rawValue = rawValue; self.milliseconds = milliseconds
            self.canonicalConsumption = canonicalConsumption; self.canonicalMilliseconds = canonicalMilliseconds
        }
        private enum CodingKeys: String, CodingKey { case row, range, rawValue, milliseconds, canonicalConsumption, canonicalMilliseconds }
        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            row = try values.decode(Int.self, forKey: .row)
            range = try values.decodeIfPresent(SourceUTF16Range.self, forKey: .range)
            rawValue = try values.decode(String.self, forKey: .rawValue)
            milliseconds = try values.decodeIfPresent(Int.self, forKey: .milliseconds)
            canonicalConsumption = try values.decodeIfPresent(OffsetConsumption.self, forKey: .canonicalConsumption) ?? .unknown
            canonicalMilliseconds = try values.decodeIfPresent(Int.self, forKey: .canonicalMilliseconds)
        }
    }
    public enum OffsetConsumption: String, Codable, Sendable { case unknown, notConsumed, consumedByCanonicalParser }
    public var rawType: LyricsRawTypes
    /// Retains lexical information too, including BOM, entity spellings and CRLF.
    public var originalText: String
    public var offsetDeclarations: [OffsetDeclaration]
    public var canonicalOffsetConsumption: OffsetConsumption
    public var sourceOffsetConsumption: OffsetConsumption
    /// The ordered XML tree preserves all language tracks, missing/empty values,
    /// raw timing strings, duplicate/unknown keys and independently timed spans.
    /// It does not invent a correspondence for ambiguous pronunciation tracks.
    public var xml: LyricsSourceXMLNode?
    public var hasNativePronunciationDeclaration: Bool
    public var nativePronunciationLanguages: [String]
}

public struct LyricsSourceXMLNode: Codable, Hashable, Sendable {
    public indirect enum Content: Codable, Hashable, Sendable {
        case text(String)
        case element(LyricsSourceXMLNode)
    }
    public var name: String
    public var qualifiedName: String
    public var namespaceURI: String?
    public var attributes: [String: String]
    public var content: [Content]
    public var text: String { content.map { switch $0 { case .text(let value): return value; case .element(let value): return value.text } }.joined() }
    public var children: [LyricsSourceXMLNode] { content.compactMap { if case .element(let value) = $0 { return value }; return nil } }
    public var descendants: [LyricsSourceXMLNode] { [self] + children.flatMap(\.descendants) }
    init(_ node: LyricsXMLNode) {
        name = node.name; qualifiedName = node.qualifiedName; namespaceURI = node.namespaceURI; attributes = node.attributes
        content = node.content.map { switch $0 { case .text(let value): return .text(value); case .node(let value): return .element(.init(value)) } }
    }
}

public extension ParseHelper {
    static func parseSource(_ input: String, format: SourceLyricsFormat = .auto) throws -> SourceDocument {
        try SourceLyricsParser.parseUnnormalized(string: input, format: format)
    }
    static func parseDetailed(_ input: String, rawType: LyricsRawTypes? = nil) throws -> LyricsParseResult {
        try ParseUtilities.check(input)
        let type = rawType ?? TypeHelper.getLyricsTypes(input)
        let lyrics: LyricsData?
        let source: SourceDocument
        var xml: LyricsSourceXMLNode?
        var diagnostics: [LyricsParseDiagnostic] = []
        var consumedOffsets: [NSRange: Int] = [:]
        let onOffset: (NSRange, Int) -> Void = { consumedOffsets[$0] = $1 }
        if type == .ttml {
            // Decode XML exactly once, then apply independent canonical/source
            // projections. Source limits and identifiers retain the iOS contract.
            let shared = try TtmlParser.readForDetailedProjection(input)
            lyrics = TtmlParser.project(shared.root, canonicalFailure: shared.canonicalFailure,
                                        diagnostic: { diagnostics.append($0) })
            let sourceRoot = shared.root.sourceNode()
            source = try SourceLyricsParser.parseTTMLProjection(sourceRoot, input: input)
            xml = LyricsSourceXMLNode(sourceRoot)
        } else {
            switch type {
            case .lrc: lyrics = try LrcParser.parse(input, onOffset: onOffset)
            case .lyricifyLines: lyrics = try LyricifyLinesParser.parse(input, onOffset: onOffset)
            case .lyricifySyllable: lyrics = try LyricifySyllableParser.parse(input, onOffset: onOffset)
            case .qrc: lyrics = try QrcParser.parse(input, onOffset: onOffset)
            case .krc: lyrics = try KrcParser.parse(input, onOffset: onOffset)
            default: lyrics = try parseLyrics(input, rawType: type)
            }
            let format: SourceLyricsFormat
            switch type {
            case .lyricifySyllable: format = .lys; case .lyricifyLines: format = .lyl
            case .lrc: format = .lrc; case .qrc, .qrcFull: format = .qrc; case .krc: format = .krc; case .yrc: format = .yrc
            case .ttml: format = .ttml; case .spotify: format = .spotify; case .musixmatch: format = .musixmatch
            case .unknown, .yrcFull, .appleJson: format = .auto
            }
            source = try parseSource(input, format: format)
        }
        let declarations = offsetDeclarations(input, consumed: consumedOffsets)
        let info = LyricsSourceInfo(rawType: type, originalText: input, offsetDeclarations: declarations,
                                    canonicalOffsetConsumption: !consumedOffsets.isEmpty ? .consumedByCanonicalParser : .notConsumed,
                                    sourceOffsetConsumption: .notConsumed, xml: xml,
                                    hasNativePronunciationDeclaration: source.nativePronunciationLanguages != nil,
                                    nativePronunciationLanguages: source.nativePronunciationLanguages ?? [])
        return .init(lyrics: lyrics, source: source, sourceInfo: info, diagnostics: diagnostics)
    }
    private static func offsetDeclarations(_ input: String, consumed: [NSRange: Int]) -> [LyricsSourceInfo.OffsetDeclaration] {
        let string = input as NSString, units = Array(input.utf16)
        var values: [NSRange: String] = [:], rowStarts = [0]
        for index in units.indices {
            if units[index] == 13 { rowStarts.append(index + (index + 1 < units.count && units[index + 1] == 10 ? 2 : 1)) }
            else if units[index] == 10 && (index == 0 || units[index - 1] != 13) { rowStarts.append(index + 1) }
        }
        for match in SourceLyricsParser.matches(#"(?i)\[offset:([^\]]*)\]"#, input) {
            values[match.range] = string.substring(with: match.range(at: 1))
        }
        // A parser preprocessing step can remove a type marker inside a tag.
        // Prefer its complete observed source extent over a shorter lexical match.
        for range in consumed.keys where values[range] == nil {
            for existing in values.keys.filter({ $0.location == range.location }) { values.removeValue(forKey: existing) }
            let tag = string.substring(with: range)
            if let colon = tag.firstIndex(of: ":"), tag.hasSuffix("]") { values[range] = String(tag[tag.index(after: colon)..<tag.index(before: tag.endIndex)]) }
        }
        var row = 0
        return values.keys.sorted { $0.location == $1.location ? $0.length < $1.length : $0.location < $1.location }.map { range in
            while row + 1 < rowStarts.count && rowStarts[row + 1] <= range.location { row += 1 }
            let raw = values[range]!, value = consumed[range]
            return .init(row: row, range: .init(location: range.location, length: range.length), rawValue: raw,
                         milliseconds: Int(raw), canonicalConsumption: value == nil ? .notConsumed : .consumedByCanonicalParser,
                         canonicalMilliseconds: value)
        }
    }

}

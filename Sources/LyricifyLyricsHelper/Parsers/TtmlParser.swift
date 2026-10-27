import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// The canonical upstream TTML view. This parser retains the C# model's line
/// order and text policy; use the separate source parser for lossless display
/// extensions such as independently timed pronunciation tracks.
public enum TtmlParser {
    static let ttmlNS = "http://www.w3.org/ns/ttml"
    static let metadataNS = "http://www.w3.org/ns/ttml#metadata"
    static let appleNS = "http://music.apple.com/lyric-ttml-internal"
    static let xmlNS = "http://www.w3.org/XML/1998/namespace"

    private static var emptyData: LyricsData {
        LyricsData(file: LyricsFileInfo(type: .ttml, syncTypes: .syllableSynced, additionalInfo: .general(.init(attributes: []))), lines: [], trackMetadata: .init())
    }
    public static func parse(_ ttml: String, useEmbeddedSimplifiedChineseLyrics: Bool = true, parsePronunciations: Bool = true, diagnostic: ((String) -> Void)? = nil) -> LyricsData {
        guard !trim(ttml).isEmpty else { return emptyData }
        let reader = CanonicalTTMLReader()
        guard let document = reader.read(ttml) else {
            if parsePronunciations { diagnostic?("TTML pronunciation parsing failed: \(reader.failure ?? "Invalid XML.")") }
            return emptyData
        }
        return project(document, useEmbeddedSimplifiedChineseLyrics: useEmbeddedSimplifiedChineseLyrics,
                       parsePronunciations: parsePronunciations, diagnostic: { diagnostic?($0.message) })
    }
    /// Both projections consume this single XML decode. The display projection
    /// keeps its established input limits; canonical limits are reported without
    /// discarding otherwise valid source data.
    static func readForDetailedProjection(_ input: String) throws -> (root: CanonicalTTMLNode, canonicalFailure: LyricsParseDiagnostic?) {
        guard input.utf8.count <= 8 * 1024 * 1024 else { throw LyricsDecodingError.tooLarge }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{feff}")))
        guard !text.isEmpty else { throw LyricsDecodingError.emptyLyrics }
        guard !text.localizedCaseInsensitiveContains("<!DOCTYPE"), !text.localizedCaseInsensitiveContains("<!ENTITY") else { throw LyricsDecodingError.invalidFormat("XML entities") }
        let reader = CanonicalTTMLReader()
        guard let root = reader.read(text, forSourceProjection: true) else { throw LyricsDecodingError.invalidFormat("XML") }
        var failure = reader.canonicalFailure
        if input.utf16.count > 4 * 1024 * 1024 {
            failure = .init(code: .resourceLimit, message: "TTML pronunciation parsing failed: TTML exceeds the supported character limit.", severity: .error)
        } else if text.hasPrefix("<?xml"), input != text {
            // XML declarations may follow a BOM, but not leading whitespace.
            let leading = input.drop(while: { $0 == "\u{feff}" })
            if !leading.hasPrefix("<?xml") {
                failure = .init(code: .invalidXML, message: "TTML pronunciation parsing failed: The XML declaration must be the first node.", severity: .error)
            }
        }
        return (root, failure)
    }
    static func project(_ document: CanonicalTTMLNode, useEmbeddedSimplifiedChineseLyrics: Bool = true,
                        parsePronunciations: Bool = true, canonicalFailure: LyricsParseDiagnostic? = nil,
                        diagnostic: ((LyricsParseDiagnostic) -> Void)? = nil) -> LyricsData {
        if let canonicalFailure { diagnostic?(canonicalFailure); return emptyData }
        let nativePronunciation = parsePronunciations && document.isElement("tt", namespace: ttmlNS)
        if parsePronunciations && !nativePronunciation {
            diagnostic?(.init(code: .nonTTMLRoot, message: "Pronunciation metadata was skipped because the root is not a TTML tt element.", elementName: document.expandedName))
        }
        var context = parseCore(document, useEmbeddedSimplifiedChineseLyrics: useEmbeddedSimplifiedChineseLyrics, pronunciation: nativePronunciation)
        if nativePronunciation { attachPronunciations(document, context: &context, diagnostic: diagnostic) }
        context.data.lines = context.lines.map { $0.value }
        return context.data
    }

    final class Leaf {
        var value: SyllableInfo
        init(_ value: SyllableInfo) { self.value = value }
    }
    final class Group {
        var leaves: [Leaf]
        var pronunciations = Pronunciations()
        init(_ leaves: [Leaf]) { self.leaves = leaves }
    }
    enum Unit {
        case leaf(Leaf), group(Group)
        var leaves: [Leaf] { switch self { case .leaf(let leaf): return [leaf]; case .group(let group): return group.leaves } }
        var value: Syllable {
            switch self {
            case .leaf(let leaf): return .syllable(leaf.value)
            case .group(let group): return .full(FullSyllableInfo(subItems: group.leaves.map(\.value), groupPronunciations: group.pronunciations))
            }
        }
    }
    final class ParsedLine {
        var plainText: String
        var plainStart: Int?
        var plainEnd: Int?
        var units: [Unit]?
        var alignment: LyricsAlignment = .unspecified
        var subLine: ParsedLine?
        var isFull = false
        var translations: [String: String] = [:]
        var wholePronunciations = Pronunciations()
        var pronunciationLanguage: String?
        init(text: String = "", start: Int? = nil, end: Int? = nil, units: [Unit]? = nil) {
            plainText = text; plainStart = start; plainEnd = end; self.units = units
        }
        var text: String { units?.map { $0.value.text }.joined() ?? plainText }
        var start: Int? { units?.first?.value.startTime ?? plainStart }
        var end: Int? { units?.last?.value.endTime ?? plainEnd }
        var leaves: [Leaf] { units?.flatMap(\.leaves) ?? [] }
        var pronunciations: Pronunciations {
            if let units { return PronunciationHelper.aggregate(units.map(\.value), overrides: wholePronunciations) }
            return wholePronunciations
        }
        var value: Line {
            if let units {
                let line = SyllableLineInfo(syllables: units.map(\.value), alignment: alignment, subLine: subLine?.value)
                return isFull ? .fullSyllable(FullSyllableLineInfo(line: line, translations: translations, pronunciationLanguage: pronunciationLanguage, unassignedPronunciations: wholePronunciations)) : .syllable(line)
            }
            let line = LineInfo(text: plainText, startTime: plainStart, endTime: plainEnd, alignment: alignment, subLine: subLine?.value)
            return isFull ? .fullLine(FullLineInfo(line: line, translations: translations, pronunciationLanguage: pronunciationLanguage, pronunciations: wholePronunciations)) : .line(line)
        }
    }
    struct SourceBackground {
        var element: CanonicalTTMLNode
        var syllables: [Leaf]
    }
    struct PronunciationLine {
        var element: CanonicalTTMLNode
        var line: ParsedLine
        var index: Int
        var backgroundSyllables: [Leaf]
        var backgroundGroups: [SourceBackground]
    }
    struct Context {
        var data: LyricsData
        var lines: [ParsedLine]
        var pronunciationLines: [PronunciationLine]
    }
    struct Translation {
        var type: String
        var language: String
        var text: String
        var spanTexts: [String]
    }
    private static func parseCore(_ root: CanonicalTTMLNode, useEmbeddedSimplifiedChineseLyrics: Bool, pronunciation: Bool) -> Context {
        var data = LyricsData(file: .init(type: .ttml, syncTypes: .syllableSynced, additionalInfo: .general(.init(attributes: []))), lines: [], trackMetadata: .init())
        parseMetadata(root, data: &data)
        let translations = parseTranslations(root), rootLanguage = root.attribute("lang", namespace: xmlNS)
        if !useEmbeddedSimplifiedChineseLyrics && isLanguage(rootLanguage, "zh-Hant") { data.trackMetadata?.language = [trim(rootLanguage ?? "")] }
        let paragraphs = root.descendantsAndSelf.filter { $0.isElement("p", namespace: ttmlNS) }
        let time: (String?) -> Int? = pronunciation ? pronunciationTime : legacyTime
        let agents = root.descendantsAndSelf.filter { $0.isElement("agent", namespace: metadataNS) }
        var agentTypes: [[UInt16]: String] = [:]
        for node in agents {
            guard let rawID = node.attribute("id", namespace: xmlNS), !trim(rawID).isEmpty else { continue }
            let id = Array(trim(rawID).utf16); if agentTypes[id] == nil { agentTypes[id] = trim(node.attribute("type") ?? "") }
        }
        var alignments: [ObjectIdentifier: LyricsAlignment] = [:], currentPerson: [UInt16]?, flipped = false
        let playbackOrder = paragraphs.enumerated().sorted {
            let left = lineStart($0.element, time: time) ?? Int.max, right = lineStart($1.element, time: time) ?? Int.max
            return left == right ? $0.offset < $1.offset : left < right
        }
        for (_, node) in playbackOrder {
            let alignment: LyricsAlignment
            if agentTypes.isEmpty { alignment = .unspecified }
            else if agentTypes.count == 1 { alignment = .left }
            else {
                let id = Array(trim(node.attribute("agent", namespace: metadataNS) ?? "").utf16)
                let type = agentTypes[id]?.lowercased()
                if type == "person" {
                    if currentPerson == nil { currentPerson = id }
                    else if currentPerson != id { flipped.toggle(); currentPerson = id }
                }
                alignment = type == "group" ? .left : type == "other" ? .right : flipped ? .right : .left
            }
            alignments[ObjectIdentifier(node)] = alignment
        }
        var lines: [ParsedLine] = [], pronunciationLines: [PronunciationLine] = []
        var anyLine = false, anySyllable = false
        for paragraph in paragraphs {
            var main: [Leaf] = [], background: [Leaf] = [], groups: [SourceBackground] = []
            collect(paragraph.content, main: &main, background: &background, backgroundContext: false, paragraph: paragraph, groups: &groups, recordGroups: pronunciation, time: time)
            let line: ParsedLine
            if !main.isEmpty { line = ParsedLine(units: main.map(Unit.leaf)); anySyllable = true }
            else {
                let text = trim(normalizeText(paragraph.value))
                guard !text.isEmpty, let begin = time(paragraph.attribute("begin")) else { continue }
                line = ParsedLine(text: text, start: begin, end: time(paragraph.attribute("end"))); anyLine = true
            }
            let alignment = alignments[ObjectIdentifier(paragraph)] ?? .unspecified
            line.alignment = alignment
            if !background.isEmpty {
                background[0].value.text = replace(background[0].value.text, pattern: #"\s+(\(|（)"#, template: "$1")
                background[background.count - 1].value.text = replace(background.last!.value.text, pattern: #"(\)|）)\s+"#, template: "$1")
                let sub = ParsedLine(units: background.map(Unit.leaf)); sub.alignment = alignment; line.subLine = sub
            }
            var final = line
            if let key = lineKey(paragraph), !key.isEmpty, let values = translations[Array(key.utf16)] {
                if let replacement = values.first(where: {
                    $0.type.caseInsensitiveCompare("replacement") == .orderedSame &&
                    (useEmbeddedSimplifiedChineseLyrics || !isLanguage(rootLanguage, "zh-Hant") || !isLanguage($0.language, "zh-Hans")) && !trim($0.text).isEmpty
                }) {
                    final = applyReplacement(final, replacement: replacement); final.alignment = alignment
                }
                let subtitles = values.filter { $0.type.caseInsensitiveCompare("subtitle") == .orderedSame }
                if !subtitles.isEmpty { applySubtitles(final, subtitles: subtitles); final.alignment = alignment }
            }
            lines.append(final)
            if pronunciation { pronunciationLines.append(.init(element: paragraph, line: final, index: lines.count - 1, backgroundSyllables: background, backgroundGroups: groups)) }
        }
        data.file?.syncTypes = anyLine && anySyllable ? .mixedSynced : anyLine ? .lineSynced : anySyllable ? .syllableSynced : .unknown
        return Context(data: data, lines: lines, pronunciationLines: pronunciationLines)
    }
    private static func collect(_ nodes: [CanonicalTTMLNode.Content], main: inout [Leaf], background: inout [Leaf], backgroundContext: Bool, paragraph: CanonicalTTMLNode, groups: inout [SourceBackground], recordGroups: Bool, time: (String?) -> Int?) {
        for node in nodes {
            switch node {
            case .other: continue
            case .text(let text), .cdata(let text):
                let value = normalizeText(text)
                if backgroundContext { background.last?.value.text += value } else { main.last?.value.text += value }
            case .element(let element):
                if element.isElement("span", namespace: ttmlNS) {
                    let isBackground = backgroundContext || (element.attribute("role", namespace: metadataNS) ?? element.attribute("role"))?.caseInsensitiveCompare("x-bg") == .orderedSame
                    if let rawBegin = element.attribute("begin"), !trim(rawBegin).isEmpty {
                        guard let begin = time(rawBegin) else { continue }
                        let end = time(element.attribute("end")) ?? begin
                        var text = normalizeText(element.value)
                        let previous = isBackground ? background.last : main.last
                        if let previous {
                            let prefix = String(text.prefix(while: { $0.isWhitespace })); previous.value.text += prefix; text.removeFirst(prefix.count)
                        }
                        guard !text.isEmpty else { continue }
                        let leaf = Leaf(SyllableInfo(text: text, startTime: begin, endTime: end))
                        if isBackground { background.append(leaf) } else { main.append(leaf) }
                        if recordGroups && isBackground {
                            let group = element.ancestorsAndSelf.prefix(while: { $0 !== paragraph }).last(where: isBackgroundSpan)
                            if let group {
                                if let index = groups.firstIndex(where: { $0.element === group }) { groups[index].syllables.append(leaf) }
                                else { groups.append(SourceBackground(element: group, syllables: [leaf])) }
                            }
                        }
                    } else {
                        collect(element.content, main: &main, background: &background, backgroundContext: isBackground, paragraph: paragraph, groups: &groups, recordGroups: recordGroups, time: time)
                    }
                } else { collect(element.content, main: &main, background: &background, backgroundContext: backgroundContext, paragraph: paragraph, groups: &groups, recordGroups: recordGroups, time: time) }
            }
        }
    }
    private static func parseMetadata(_ root: CanonicalTTMLNode, data: inout LyricsData) {
        let metadata = root.descendantsAndSelf.first { $0.isElement("metadata", namespace: ttmlNS) }
        let itunes = root.descendantsAndSelf.first { $0.isElement("iTunesMetadata", namespace: appleNS) }
        var roots: [CanonicalTTMLNode] = []
        for node in [itunes, metadata, root].compactMap({ $0 }) where !roots.contains(where: { $0 === node }) { roots.append(node) }
        var track = TrackMetadata()
        track.title = metadataValue(roots, keys: ["title", "trackTitle", "songTitle", "songName", "musicName"])
        track.artist = metadataValue(roots, keys: ["artist", "artists", "artistName", "songArtist", "singer", "performer", "performers"])
        track.album = metadataValue(roots, keys: ["album", "albumName"])
        track.albumArtist = metadataValue(roots, keys: ["albumArtist", "albumArtistName"])
        track.isrc = metadataValue(roots, keys: ["isrc"])
        let bodyDuration = root.descendantsAndSelf.filter { $0.isElement("body", namespace: ttmlNS) }.compactMap { $0.attribute("dur") }.first { !trim($0).isEmpty }
        track.durationMs = legacyTime(bodyDuration)
        if track.durationMs == nil {
            for key in ["durationMs", "durationInMillis", "duration", "length"] {
                guard let value = metadataValue(roots, keys: [key]), !trim(value).isEmpty else { continue }
                if let integer = Int(trim(value)), integer >= Int32.min && integer <= Int32.max,
                   key.lowercased().contains("ms") || key.lowercased().contains("millis") || integer > 10_000 { track.durationMs = integer }
                else { track.durationMs = legacyTime(value) }
                if track.durationMs != nil { break }
            }
        }
        let rootLanguage = root.attribute("lang", namespace: xmlNS)
        let simplified = root.descendantsAndSelf.contains {
            $0.isElement("translation", namespace: appleNS) && trim($0.attribute("type") ?? "").caseInsensitiveCompare("replacement") == .orderedSame &&
                isLanguage(rootLanguage, "zh-Hant") && isLanguage(trim($0.attribute("lang", namespace: xmlNS) ?? ""), "zh-Hans")
        }
        if simplified { track.language = ["zh-Hans"] }
        else if let rootLanguage, !trim(rootLanguage).isEmpty { track.language = [trim(rootLanguage)] }
        data.trackMetadata = track
        if let leading = itunes?.attribute("leadingSilence"), !trim(leading).isEmpty { data.file?.additionalInfo = .general(.init(attributes: [.init(key: "leadingSilence", value: leading)])) }
        let writers = itunes?.descendants.filter { $0.isElement("songwriter", namespace: appleNS) }.map { trim($0.value) }.filter { !$0.isEmpty } ?? []
        if !writers.isEmpty { data.writers = writers }
    }
    private static func metadataValue(_ roots: [CanonicalTTMLNode], keys: [String]) -> String? {
        func normalized(_ key: String) -> String { key.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.lowercased() }
        let names = Set(keys.map(normalized))
        for root in roots { for element in root.descendantsAndSelf {
            for attribute in element.attributes where names.contains(normalized(attribute.localName)) && !trim(attribute.value).isEmpty { return trim(attribute.value) }
            if let key = element.attribute("key") ?? element.attribute("name") ?? element.attribute("property"), !trim(key).isEmpty, names.contains(normalized(key)) {
                let value = element.attribute("value") ?? element.attribute("content") ?? trim(element.ownText)
                if !trim(value).isEmpty { return trim(value) }
            }
            if names.contains(normalized(element.localName)), !trim(element.ownText).isEmpty { return trim(element.ownText) }
        } }
        return nil
    }
    private static func parseTranslations(_ root: CanonicalTTMLNode) -> [[UInt16]: [Translation]] {
        var result: [[UInt16]: [Translation]] = [:]
        for track in root.descendantsAndSelf where track.isElement("translation", namespace: appleNS) {
            let type = trim(track.attribute("type") ?? ""), language = trim(track.attribute("lang", namespace: xmlNS) ?? "")
            for text in track.children where text.isElement("text", namespace: appleNS) {
                let key = Array(trim(text.attribute("for") ?? "").utf16), value = trim(normalizeText(text.value))
                guard !key.isEmpty, !value.isEmpty else { continue }
                let spans = text.descendants.filter { $0.isElement("span", namespace: ttmlNS) && !trim($0.attribute("begin") ?? "").isEmpty }.map { normalizeText($0.value) }.filter { !$0.isEmpty }
                let translation = Translation(type: type, language: language, text: value, spanTexts: spans)
                if let index = result[key]?.firstIndex(where: { $0.type == type && $0.language == language }) { result[key]?[index] = translation }
                else { result[key, default: []].append(translation) }
            }
        }
        return result
    }
    private static func applyReplacement(_ line: ParsedLine, replacement: Translation) -> ParsedLine {
        let existingSub = line.subLine
        var mainText = normalizeText(replacement.text), backgroundText: String?
        if existingSub != nil {
            let split = splitParentheses(mainText, keepBrackets: true); mainText = split.0; backgroundText = split.1
            if let value = backgroundText { backgroundText = replace(replace(normalizeText(value), pattern: #"\s+(\(|（)"#, template: "$1"), pattern: #"(\)|）)\s+"#, template: "$1") }
        }
        func replaceLine(_ source: ParsedLine, text: String, parts: [String]?) -> ParsedLine {
            let text = normalizeText(text)
            guard let units = source.units else { source.plainText = text; return source }
            var leaves: [Leaf] = []
            if let parts, !parts.isEmpty, parts.count == units.count {
                for (unit, part) in zip(units, parts) {
                    let original = unit.value.text
                    let leading = String(original.prefix(while: { $0.isWhitespace })), trailing = String(original.reversed().prefix(while: { $0.isWhitespace }).reversed())
                    leaves.append(Leaf(.init(text: leading + normalizeText(part) + trailing, startTime: unit.value.startTime, endTime: unit.value.endTime)))
                }
            } else if units.reduce(0, { $0 + $1.value.text.utf16.count }) == text.utf16.count, !text.isEmpty {
                let raw = text as NSString; var location = 0
                for unit in units { let length = unit.value.text.utf16.count; leaves.append(Leaf(.init(text: raw.substring(with: .init(location: location, length: length)), startTime: unit.value.startTime, endTime: unit.value.endTime))); location += length }
            } else { leaves = [Leaf(.init(text: text, startTime: source.start ?? 0, endTime: source.end ?? source.start ?? 0))] }
            return ParsedLine(units: leaves.map(Unit.leaf))
        }
        let main = replaceLine(line, text: mainText, parts: existingSub == nil ? replacement.spanTexts : nil)
        if let existingSub, let backgroundText, !trim(backgroundText).isEmpty { main.subLine = replaceLine(existingSub, text: backgroundText, parts: nil) }
        else { main.subLine = existingSub }
        return main
    }
    private static func applySubtitles(_ line: ParsedLine, subtitles: [Translation]) {
        var entries: [(String, String)] = []
        for subtitle in subtitles {
            let language = trim(subtitle.language), key = language.isEmpty ? "und" : language.lowercased().hasPrefix("zh") ? "zh" : language
            if !entries.contains(where: { $0.0.caseInsensitiveCompare(key) == .orderedSame }) { entries.append((key, subtitle.text)) }
        }
        line.isFull = true
        for (language, value) in entries {
            let (main, background) = splitParentheses(value, keepBrackets: false)
            if !trim(main).isEmpty && line.translations[language] == nil { line.translations[language] = main }
            if let sub = line.subLine, let background, !trim(background).isEmpty {
                sub.isFull = true; if sub.translations[language] == nil { sub.translations[language] = background }
            }
        }
    }
    private static func splitParentheses(_ text: String, keepBrackets: Bool) -> (String, String?) {
        let text = normalizeText(text), regex = try! NSRegularExpression(pattern: #"\(([^)]*)\)|（([^）]*)）"#)
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return (normalizeSpaces(text), nil) }
        let raw = text as NSString, main = normalizeSpaces(raw.replacingCharacters(in: match.range, with: ""))
        if keepBrackets { return (main, raw.substring(with: match.range)) }
        let range = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
        let background = normalizeSpaces(raw.substring(with: range)); return (main, background.isEmpty ? nil : background)
    }
    static func legacyTime(_ raw: String?) -> Int? {
        guard var value = raw.map(trim), !value.isEmpty else { return nil }
        if value.lowercased().hasSuffix("s") { value.removeLast() }
        let pieces = value.components(separatedBy: ":")
        let seconds: Double?
        if pieces.count == 2, let minutes = Double(pieces[0]), let tail = Double(pieces[1]) { seconds = minutes * 60 + tail }
        else if pieces.count == 3, let hours = Double(pieces[0]), let minutes = Double(pieces[1]), let tail = Double(pieces[2]) { seconds = hours * 3600 + minutes * 60 + tail }
        else { seconds = Double(value.replacingOccurrences(of: ":", with: ".")) }
        guard let seconds, seconds.isFinite else { return nil }
        let milliseconds = (seconds * 1000).rounded(.toNearestOrAwayFromZero)
        guard milliseconds >= Double(Int32.min), milliseconds <= Double(Int32.max) else { return nil }; return Int(milliseconds)
    }
    private static func lineStart(_ line: CanonicalTTMLNode, time: (String?) -> Int?) -> Int? {
        time(line.attribute("begin")) ?? line.descendants.filter { $0.isElement("span", namespace: ttmlNS) }.compactMap { time($0.attribute("begin")) }.min()
    }
    static func lineKey(_ node: CanonicalTTMLNode) -> String? { node.attribute("key", namespace: appleNS) ?? node.attribute("key") }
    static func isLanguage(_ language: String?, _ prefix: String) -> Bool {
        guard let language, !trim(language).isEmpty else { return false }
        return language.caseInsensitiveCompare(prefix) == .orderedSame || language.lowercased().hasPrefix(prefix.lowercased() + "-")
    }
    static func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    static func normalizeText(_ text: String) -> String { text.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "") }
    private static func normalizeSpaces(_ text: String) -> String { replace(trim(text), pattern: #"\s+"#, template: " ") }
    private static func replace(_ text: String, pattern: String, template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }
}

final class CanonicalTTMLNode {
    enum Content { case text(String), cdata(String), element(CanonicalTTMLNode), other }
    struct Attribute { var qualifiedName: String; var localName: String; var namespace: String; var value: String }
    let qualifiedName: String
    let localName: String
    let namespace: String
    let attributes: [Attribute]
    weak var parent: CanonicalTTMLNode?
    var content: [Content] = []
    init(qualifiedName: String, localName: String, namespace: String, attributes: [Attribute], parent: CanonicalTTMLNode?) {
        self.qualifiedName = qualifiedName; self.localName = localName; self.namespace = namespace; self.attributes = attributes; self.parent = parent
    }
    var expandedName: String { namespace.isEmpty ? localName : "{\(namespace)}\(localName)" }
    func isElement(_ name: String, namespace: String) -> Bool { localName == name && self.namespace == namespace }
    func attribute(_ name: String, namespace: String = "") -> String? { attributes.first { $0.localName == name && $0.namespace == namespace }?.value }
    var children: [CanonicalTTMLNode] { content.compactMap { if case .element(let node) = $0 { return node }; return nil } }
    var descendants: [CanonicalTTMLNode] { children.flatMap(\.descendantsAndSelf) }
    var descendantsAndSelf: [CanonicalTTMLNode] { [self] + descendants }
    var ancestorsAndSelf: [CanonicalTTMLNode] { [self] + (parent?.ancestorsAndSelf ?? []) }
    var ownText: String { content.compactMap { switch $0 { case .text(let value), .cdata(let value): return value; default: return nil } }.joined() }
    var value: String { content.map { switch $0 { case .text(let text), .cdata(let text): return text; case .element(let node): return node.value; case .other: return "" } }.joined() }
    func sourceNode() -> LyricsXMLNode {
        let node = LyricsXMLNode(name: qualifiedName, attributes: Dictionary(uniqueKeysWithValues: attributes.map { ($0.qualifiedName, $0.value) }))
        for item in content {
            switch item {
            case .text(let value):
                // Source XMLParser ignores comments/PI and joins character
                // callbacks, including text after a CDATA section.
                if case .text(let previous)? = node.content.last { node.content[node.content.count - 1] = .text(previous + value) }
                else { node.content.append(.text(value)) }
            case .cdata(let value): node.content.append(.text(value))
            case .element(let child):
                let projected = child.sourceNode(); projected.parent = node; node.content.append(.node(projected))
            case .other: continue
            }
        }
        return node
    }

}

private final class CanonicalTTMLReader: NSObject, XMLParserDelegate {
    var failure: String?
    var canonicalFailure: LyricsParseDiagnostic?
    private var forSourceProjection = false
    private var root: CanonicalTTMLNode?
    private var current: CanonicalTTMLNode?
    private var namespaces: [[String: String]] = [["xml": TtmlParser.xmlNS]]
    private var count = 0
    private var attributeOrders: [[String]] = []
    private var elementIndex = 0
    func read(_ text: String, forSourceProjection: Bool = false) -> CanonicalTTMLNode? {
        self.forSourceProjection = forSourceProjection
        if text.utf16.count > 4 * 1024 * 1024 {
            if forSourceProjection { canonicalFailure = .init(code: .resourceLimit, message: "TTML pronunciation parsing failed: TTML exceeds the supported character limit.", severity: .error) }
            else { failure = "TTML exceeds the supported character limit."; return nil }
        }
        guard let orders = Self.orderedAttributes(text) else { failure = "DTD and entity declarations are prohibited."; return nil }
        attributeOrders = orders
        let parser = XMLParser(data: Data(text.utf8)); parser.delegate = self; parser.shouldResolveExternalEntities = false
        guard parser.parse(), failure == nil else { if failure == nil { failure = parser.parserError?.localizedDescription }; return nil }
        return root
    }
    private static func orderedAttributes(_ text: String) -> [[String]]? {
        let bytes = Array(text.utf8)
        var result: [[String]] = [], index = 0
        func matches(_ token: [UInt8], at position: Int) -> Bool {
            position + token.count <= bytes.count && bytes[position..<(position + token.count)].elementsEqual(token)
        }
        func skip(through token: [UInt8]) {
            while index < bytes.count && !matches(token, at: index) { index += 1 }
            index = min(bytes.count, index + token.count)
        }
        func whitespace(_ byte: UInt8) -> Bool { byte == 32 || byte == 9 || byte == 10 || byte == 13 }
        while index < bytes.count {
            guard bytes[index] == 60 else { index += 1; continue }
            if matches(Array("<!--".utf8), at: index) { index += 4; skip(through: Array("-->".utf8)); continue }
            if matches(Array("<![CDATA[".utf8), at: index) { index += 9; skip(through: Array("]]>".utf8)); continue }
            if matches(Array("<?".utf8), at: index) { index += 2; skip(through: Array("?>".utf8)); continue }
            index += 1
            guard index < bytes.count else { break }
            if bytes[index] == 33 { return nil }
            if bytes[index] == 47 { skip(through: [62]); continue }
            while index < bytes.count && !whitespace(bytes[index]) && bytes[index] != 62 && bytes[index] != 47 { index += 1 }
            var names: [String] = []
            while index < bytes.count {
                while index < bytes.count && whitespace(bytes[index]) { index += 1 }
                guard index < bytes.count, bytes[index] != 62, bytes[index] != 47 else { break }
                let start = index
                while index < bytes.count && !whitespace(bytes[index]) && bytes[index] != 61 && bytes[index] != 62 { index += 1 }
                guard index > start else { index += 1; continue }
                names.append(String(decoding: bytes[start..<index], as: UTF8.self))
                while index < bytes.count && whitespace(bytes[index]) { index += 1 }
                guard index < bytes.count, bytes[index] == 61 else { continue }; index += 1
                while index < bytes.count && whitespace(bytes[index]) { index += 1 }
                guard index < bytes.count else { break }
                let quote = bytes[index]
                guard quote == 34 || quote == 39 else { continue }; index += 1
                while index < bytes.count && bytes[index] != quote { index += 1 }
                if index < bytes.count { index += 1 }
            }
            result.append(names)
            skip(through: [62])
        }
        return result
    }
    private func increment(_ parser: XMLParser) -> Bool {
        count += 1
        if count > 200_000 || namespaces.count > 129 {
            if forSourceProjection {
                canonicalFailure = .init(code: .resourceLimit, message: "TTML pronunciation parsing failed: TTML exceeds the supported node or nesting limit.", severity: .error)
            } else { failure = "TTML exceeds the supported node or nesting limit."; parser.abortParsing(); return false }
        }
        return true
    }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        guard increment(parser) else { return }
        if forSourceProjection && (elementIndex + 1 >= 100_000 || namespaces.count >= 128) {
            failure = "TTML exceeds the supported source element or nesting limit."; parser.abortParsing(); return
        }
        var scope = namespaces.last ?? [:]
        for (key, value) in attributeDict { if key == "xmlns" { scope[""] = value } else if key.hasPrefix("xmlns:") { scope[String(key.dropFirst(6))] = value } }
        namespaces.append(scope)
        func name(_ raw: String, attribute: Bool) -> (String, String) {
            let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 2 { return (parts[1], scope[parts[0]] ?? "") }
            return (raw, attribute ? "" : scope[""] ?? "")
        }
        let (local, namespace) = name(elementName, attribute: false)
        // XMLParser supplies a dictionary, whereas XElement.Attributes preserves source
        // order. Keep that order for the upstream metadata precedence contract.
        let order = elementIndex < attributeOrders.count ? attributeOrders[elementIndex] : attributeDict.keys.sorted()
        elementIndex += 1
        let attrs = order.compactMap { key -> CanonicalTTMLNode.Attribute? in
            guard let value = attributeDict[key] else { return nil }
            let (local, namespace) = name(key, attribute: true)
            return .init(qualifiedName: key, localName: local, namespace: namespace, value: value)
        }
        let node = CanonicalTTMLNode(qualifiedName: qName ?? elementName, localName: local, namespace: namespace, attributes: attrs, parent: current)
        if let current { current.content.append(.element(node)) } else { root = node }; current = node
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard let current else { return }
        if case .text(let previous)? = current.content.last { current.content[current.content.count - 1] = .text(previous + string) }
        else { guard increment(parser) else { return }; current.content.append(.text(string)) }
    }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard let current, let text = String(data: CDATABlock, encoding: .utf8), increment(parser) else { return }
        current.content.append(.cdata(text))
    }
    func parser(_ parser: XMLParser, foundComment comment: String) {
        guard let current, increment(parser) else { return }; current.content.append(.other)
    }
    func parser(_ parser: XMLParser, foundProcessingInstructionWithTarget target: String, data: String?) {
        guard let current, increment(parser) else { return }; current.content.append(.other)
    }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) { current = current?.parent; if namespaces.count > 1 { namespaces.removeLast() } }
    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) { failure = parseError.localizedDescription }
}

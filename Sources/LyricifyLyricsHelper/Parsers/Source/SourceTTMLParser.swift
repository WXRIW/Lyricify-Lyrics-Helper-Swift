// Swift adaptation of Lyricify Lyrics Helper's Apple TTML extensions; see NOTICE.
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public final class LyricsXMLNode {
    enum Content { case text(String), node(LyricsXMLNode) }
    public let name: String
    public let qualifiedName: String
    public let attributes: [String: String]
    var content: [Content] = []
    weak var parent: LyricsXMLNode?
    init(name: String, attributes: [String: String]) { self.qualifiedName = name; self.name = name.components(separatedBy: ":").last ?? name; self.attributes = attributes }
    public var namespaceURI: String? {
        let parts = qualifiedName.components(separatedBy: ":")
        let declaration = parts.count > 1 ? "xmlns:\(parts[0])" : "xmlns"
        var node: LyricsXMLNode? = self
        while let value = node {
            if let namespace = value.attributes[declaration] { return namespace }
            node = value.parent
        }
        return nil
    }
    public var children: [LyricsXMLNode] { content.compactMap { if case .node(let node) = $0 { return node }; return nil } }
    public var descendants: [LyricsXMLNode] { [self] + children.flatMap(\.descendants) }
    public var text: String { content.map { switch $0 { case .text(let s): return s; case .node(let n): return n.text } }.joined() }
    public func attr(_ key: String) -> String? { attributes[key] ?? attributes.first { $0.key.components(separatedBy: ":").last == key }?.value }
}
public final class LyricsXMLTree: NSObject, XMLParserDelegate {
    var root: LyricsXMLNode?
    var current: LyricsXMLNode?
    var count = 0
    var depth = 0
    public static func parse(_ string: String) throws -> LyricsXMLNode {
        guard string.utf8.count <= 8 * 1024 * 1024 else { throw LyricsDecodingError.tooLarge }
        guard !string.localizedCaseInsensitiveContains("<!DOCTYPE"), !string.localizedCaseInsensitiveContains("<!ENTITY") else { throw LyricsDecodingError.invalidFormat("XML entities") }
        let delegate = LyricsXMLTree()
        let parser = XMLParser(data: Data(string.utf8)); parser.shouldResolveExternalEntities = false; parser.delegate = delegate
        guard parser.parse(), let root = delegate.root else { throw LyricsDecodingError.invalidFormat("XML") }; return root
    }
    public func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        count += 1; depth += 1
        guard count < 100_000, depth < 128 else { parser.abortParsing(); return }
        let node = LyricsXMLNode(name: qName ?? elementName, attributes: attributeDict)
        node.parent = current; current?.content.append(.node(node)); if root == nil { root = node }; current = node
    }
    public func parser(_ parser: XMLParser, foundCharacters string: String) {
        // XMLParser can split one text node at entities or arbitrary buffer
        // boundaries. Whitespace decisions must use the whole node.
        if let current, case .text(let previous)? = current.content.last {
            current.content[current.content.count - 1] = .text(previous + string)
        } else { current?.content.append(.text(string)) }
    }
    public func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { if let text = String(data: CDATABlock, encoding: .utf8) { current?.content.append(.text(text)) } }
    public func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) { current = current?.parent; depth -= 1 }
}

public enum SourceTTMLParser {
    private struct AgentAlignmentState {
        let agents: [[UInt16]: String]
        private var currentPersonID: [UInt16]?
        private var isFlipped = false

        init(_ nodes: [LyricsXMLNode]) {
            var agents: [[UInt16]: String] = [:]
            for node in nodes {
                guard let rawID = node.attr("id")?.trimmingCharacters(in: .whitespacesAndNewlines), !rawID.isEmpty else { continue }
                let id = Array(rawID.utf16)
                guard agents[id] == nil else { continue }
                agents[id] = (node.attr("type") ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            }
            self.agents = agents
        }

        mutating func alignment(for agentID: String?) -> SourceAlignment {
            // The Helper uses its unique declared-agent set for single/duet
            // mode; an undeclared ID alone cannot create a second singer.
            guard agents.count > 1 else { return .leading }
            let id = Array((agentID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "").utf16)
            switch agents[id] {
            case "person":
                if let currentPersonID, currentPersonID != id { isFlipped.toggle() }
                currentPersonID = id
            case "group": return .leading
            case "other": return .trailing
            default: break
            }
            // Group/other do not replace the active person. Missing agents
            // and unknown types retain that person's current normal/flipped side.
            return isFlipped ? .trailing : .leading
        }
    }

    private static func alignmentStart(_ node: LyricsXMLNode) -> Double {
        if let start = time(node.attr("begin")), start.isFinite { return start }
        return node.descendants.filter { $0.name == "span" }
            .compactMap { time($0.attr("begin")) }.filter(\.isFinite).min() ?? .greatestFiniteMagnitude
    }

    static func time(_ string: String?) -> Double? {
        guard let string else { return nil }
        let value = string.trimmingCharacters(in: .whitespaces)
        if value.hasSuffix("ms") { return Double(value.dropLast(2)).map { $0 / 1000 } }
        for (suffix, multiplier) in [("h", 3600.0), ("m", 60.0), ("s", 1.0)] where value.hasSuffix(suffix) { return Double(value.dropLast()).map { $0 * multiplier } }
        let parts = value.split(separator: ":").compactMap { Double($0) }
        if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
        if parts.count == 2 { return parts[0] * 60 + parts[1] }
        return Double(value)
    }
    public static func parse(_ string: String) throws -> SourceDocument {
        try parse(root: LyricsXMLTree.parse(string))
    }
    /// Projects an already decoded source tree without re-reading XML.
    static func parse(root: LyricsXMLNode) throws -> SourceDocument {
        guard root.name == "tt" else { throw LyricsDecodingError.invalidFormat("TTML") }
        // Source association keys are exact UTF-16 identities, not normalized text.
        var translations: [[UInt16]: [(String, String, LyricsXMLNode)]] = [:]
        var pronunciations: [[UInt16]: [(String, LyricsXMLNode)]] = [:]
        let pronunciationTracks = root.descendants.filter { node in
            node.name == "transliteration" || node.name == "pronunciation"
                || node.name == "translation" && ["pronunciation", "romanization", "transliteration"].contains(node.attr("type") ?? "")
        }
        let hasPronunciationDeclaration = !pronunciationTracks.isEmpty
            || root.descendants.contains { $0.name == "transliterations" }
            || root.descendants.contains {
                let role = ($0.attr("role") ?? "").lowercased()
                return isAuxiliaryRole(role) && !role.contains("translation")
            }
        var pronunciationLanguages: [String] = []
        for track in pronunciationTracks {
            if let language = track.attributes["xml:lang"], !pronunciationLanguages.contains(language) {
                pronunciationLanguages.append(language)
            }
        }
        for node in root.descendants where node.name == "translation" {
            for text in node.children where text.name == "text" {
                if let key = text.attr("for") { translations[Array(key.utf16), default: []].append((node.attr("type") ?? "subtitle", node.attr("lang") ?? "", text)) }
            }
        }
        // Apple's native pronunciation track is not a translation with a
        // special type: it has its own transliterations/transliteration tree.
        for node in root.descendants where node.name == "transliteration" || node.name == "pronunciation" {
            for text in node.children where text.name == "text" {
                if let key = text.attr("for") {
                    var ancestor: LyricsXMLNode? = text
                    var language = ""
                    while let current = ancestor {
                        if let value = current.attributes["xml:lang"] { language = value.trimmingCharacters(in: .whitespacesAndNewlines); break }
                        ancestor = current.parent
                    }
                    if let declared = text.attributes["xml:lang"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !declared.isEmpty, !pronunciationLanguages.contains(where: { $0.caseInsensitiveCompare(declared) == .orderedSame }) {
                        pronunciationLanguages.append(declared)
                    }
                    pronunciations[Array(key.utf16), default: []].append((language, text))
                }
            }
        }
        var agentAlignment = AgentAlignmentState(root.descendants.filter { $0.name == "agent" })
        let paragraphs = root.descendants.filter { $0.name == "p" && !isTranslation($0) }
        // Do not assign a native track when the same key identifies more than
        // one source paragraph: the relationship cannot be determined.
        var paragraphKeyCounts: [[UInt16]: Int] = [:]
        for paragraph in root.descendants where paragraph.name == "p" {
            if let key = paragraph.attr("key") ?? paragraph.attr("id") { paragraphKeyCounts[Array(key.utf16), default: 0] += 1 }
        }
        var alignmentByParagraph: [ObjectIdentifier: SourceAlignment] = [:]
        var playbackOrder: [(index: Int, node: LyricsXMLNode, start: Double)] = []
        playbackOrder.reserveCapacity(paragraphs.count)
        for (index, paragraph) in paragraphs.enumerated() {
            playbackOrder.append((index: index, node: paragraph, start: alignmentStart(paragraph)))
        }
        playbackOrder.sort { left, right in
            left.start == right.start ? left.index < right.index : left.start < right.start
        }
        for paragraph in playbackOrder {
            alignmentByParagraph[ObjectIdentifier(paragraph.node)] = agentAlignment.alignment(for: paragraph.node.attr("agent"))
        }
        var result: [SourceLine] = []
        for node in paragraphs {
            let start = time(node.attr("begin")) ?? 0
            let end = time(node.attr("end")) ?? (time(node.attr("dur")).map { start + $0 } ?? start)
            var main: [(String, Double, Double)] = [], backing: [(String, Double, Double)] = []
            collect(node, start: start, end: end, isBackground: false, main: &main, backing: &backing)
            let alignment = alignmentByParagraph[ObjectIdentifier(node)] ?? .leading
            let timed = node.descendants.contains { $0.name == "span" && $0.attr("begin") != nil }
            var line = SourceLyricsParser.makeLine(main, alignment: alignment)
            if !timed { line.words = []; line.start = start; line.end = end }
            let backgroundEntries = backgroundGroups(node).compactMap { backingNode -> (node: LyricsXMLNode, line: SourceLine)? in
                var unused: [(String, Double, Double)] = [], parts: [(String, Double, Double)] = []
                collect(backingNode, start: start, end: end, isBackground: true, main: &unused, backing: &parts)
                guard !parts.isEmpty else { return nil }
                return (backingNode, SourceLyricsParser.makeLine(parts, alignment: alignment))
            }
            let backingNodes = backgroundEntries.map(\.node)
            line.backgroundVocals = backgroundEntries.map(\.line)
            var languageNode: LyricsXMLNode? = node
            while let inherited = languageNode {
                if let language = inherited.attributes["xml:lang"] { line.languageCode = language; break }
                languageNode = inherited.parent
            }
            for index in line.backgroundVocals.indices {
                line.backgroundVocals[index].languageCode = backingNodes[index].attributes["xml:lang"] ?? line.languageCode
            }
            applyInlineAuxiliary(node, backingNodes: backingNodes, line: &line)
            if let key = node.attr("key") ?? node.attr("id"), let values = translations[Array(key.utf16)] {
                let subtitles = values.filter { $0.0 == "subtitle" }.sorted { $0.1.hasPrefix("zh") && !$1.1.hasPrefix("zh") }
                if let translated = subtitles.first {
                    applyAuxiliary(translated.2, pronunciation: false, line: &line)
                }
                if let pron = values.first(where: { ["pronunciation", "romanization", "transliteration"].contains($0.0) }) {
                    applyAuxiliary(pron.2, pronunciation: true, line: &line)
                }
                if let replacement = values.first(where: { $0.0 == "replacement" && $0.1.hasPrefix("zh-Hans") }) {
                    let text = clean(replacement.2.text).trimmingCharacters(in: .whitespaces)
                    var replacementPieces: [(String, Double, Double)] = [], unused: [(String, Double, Double)] = []
                    collect(replacement.2, start: 0, end: 0, isBackground: false, main: &replacementPieces, backing: &unused)
                    let replacementParts = replacementPieces.map(\.0)
                    let timing = line.words.flatMap(\.syllables)
                    if replacementParts.count == timing.count && !timing.isEmpty {
                        let new = SourceLyricsParser.makeLine(zip(replacementParts, timing).map { ($0.0, $0.1.start, $0.1.end) }, alignment: alignment)
                        line.text = new.text; line.words = new.words
                    } else if text.utf16.count == line.text.utf16.count, !timing.isEmpty {
                        let new = SourceLyricsParser.makeLine(timing.map { ((text as NSString).substring(with: $0.range.nsRange), $0.start, $0.end) }, alignment: alignment)
                        line.text = new.text; line.words = new.words
                    } else if !text.isEmpty { line.text = text; line.words = [] }
                }
            }
            if let key = node.attr("key") ?? node.attr("id"), paragraphKeyCounts[Array(key.utf16), default: 0] <= 1,
               let values = pronunciations[Array(key.utf16)] {
                // The canonical parser rejects all entries for a repeated
                // line/language pair. Keep the complete source XML and native
                // declaration, but do not choose an arbitrary duplicate.
                var languageCounts: [String: Int] = [:]
                for value in values { languageCounts[value.0.uppercased(), default: 0] += 1 }
                let unique = values.filter { languageCounts[$0.0.uppercased()] == 1 }
                if let pronunciation = preferredPronunciation(unique, language: line.languageCode) {
                    applyAuxiliary(pronunciation, pronunciation: true, line: &line, sourceBackgrounds: backingNodes)
                }
            }
            // Keep a timed blank until shared normalization can use its onset
            // as the prior line-only end, without creating an empty visual row.
            if line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, line.backgroundVocals.isEmpty {
                line.start = start; line.end = end
            }
            result.append(line)
        }
        let metadata = root.descendants.filter { ["title", "songName", "artist", "songwriter", "songWriter", "writer"].contains($0.name) }
        return SourceDocument(lines: result, title: metadata.first { ["title", "songName"].contains($0.name) }?.text, artist: metadata.first { $0.name == "artist" }?.text, authors: metadata.filter { ["songwriter", "songWriter", "writer"].contains($0.name) }.map(\.text), isSynced: root.descendants.contains { $0.name == "p" && ($0.attr("begin") != nil || $0.descendants.contains { $0.attr("begin") != nil }) }, vocalistCount: agentAlignment.agents.isEmpty ? nil : agentAlignment.agents.count, nativePronunciationLanguages: hasPronunciationDeclaration ? pronunciationLanguages : nil)
    }
    static func isTranslation(_ node: LyricsXMLNode) -> Bool {
        var ancestor: LyricsXMLNode? = node
        while let value = ancestor {
            if ["translation", "transliteration", "pronunciation"].contains(value.name) || isAuxiliaryRole(value.attr("role") ?? "") { return true }
            ancestor = value.parent
        }
        return false
    }
    static func clean(_ text: String) -> String { text.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\t", with: "") }
    private static func auxiliaryText(_ node: LyricsXMLNode, hasBackground: Bool) -> (main: String, backgrounds: [String]) {
        // Preserve explicit TTML background roles before flattening subtitle
        // text; otherwise their translation is folded into the lead line.
        if hasBackground, node.descendants.contains(where: {
            let role = ($0.attr("role") ?? "").lowercased()
            return role.contains("x-bg") || role.contains("background")
        }) {
            var main: [(String, Double, Double)] = [], backing: [(String, Double, Double)] = []
            collect(node, start: 0, end: 0, isBackground: false, main: &main, backing: &backing)
            let backgrounds = backgroundGroups(node).map { value in
                let text = clean(value.text).trimmingCharacters(in: .whitespacesAndNewlines)
                return splitBackground(text).background ?? text
            }
            return (main.map { $0.0 }.joined().trimmingCharacters(in: .whitespacesAndNewlines),
                backgrounds)
        }
        let text = clean(node.text).trimmingCharacters(in: .whitespacesAndNewlines)
        if hasBackground {
            let split = splitBackground(text)
            return (split.main, split.background.map { [$0] } ?? [])
        }
        return (text, [])
    }
    /// Native pronunciation is source text: preserve whitespace and <br/>,
    /// and never substitute the lyric clock for missing pronunciation timing.
    private static func nativePronunciation(_ node: LyricsXMLNode, skipBackground: Bool) -> (text: String, words: [SourceTimedWord]) {
        var text = "", words: [SourceTimedWord] = [], utf16Offset = 0
        func append(_ value: String, begin: Double?, end: Double?) {
            let location = utf16Offset, length = value.utf16.count
            text += value
            utf16Offset += length
            guard !value.isEmpty, let begin, let end, begin.isFinite, end.isFinite, begin >= 0, end >= begin else { return }
            let range = SourceUTF16Range(location: location, length: length)
            let span = SourceTimedSyllable(text: value, range: range, start: begin, end: end)
            if let last = words.indices.last, words[last].end == end, words[last].start == begin,
               words[last].range.location + words[last].range.length == location {
                words[last].text += value
                words[last].range.length += range.length
                words[last].syllables[0].text += value
                words[last].syllables[0].range.length += range.length
            } else { words.append(SourceTimedWord(text: value, range: range, start: begin, end: end, syllables: [span])) }
        }
        func visit(_ element: LyricsXMLNode, begin: Double?, end: Double?, invalidContainer: Bool) {
            let role = (element.attr("role") ?? "").lowercased()
            if skipBackground && (role.contains("x-bg") || role.contains("background")) { return }
            var nextBegin = begin, nextEnd = end
            if let raw = element.attr("begin") { nextBegin = time(raw) }
            if let raw = element.attr("end") { nextEnd = time(raw) }
            let invalid = invalidContainer || element.attr("timeContainer").map { $0.caseInsensitiveCompare("par") != .orderedSame } == true
            if invalid { nextBegin = nil; nextEnd = nil }
            if element.name == "br" { append("\n", begin: nextBegin, end: nextEnd); return }
            for content in element.content {
                switch content {
                case .text(let value): append(value, begin: nextBegin, end: nextEnd)
                case .node(let child): visit(child, begin: nextBegin, end: nextEnd, invalidContainer: invalid)
                }
            }
        }
        visit(node, begin: nil, end: nil, invalidContainer: false)
        return (text, words)
    }
    private static func applyAuxiliary(_ node: LyricsXMLNode, pronunciation: Bool, line: inout SourceLine, sourceBackgrounds: [LyricsXMLNode]? = nil) {
        let groups = backgroundGroups(node)
        let parts = auxiliaryText(node, hasBackground: !line.backgroundVocals.isEmpty)
        let native = pronunciation && sourceBackgrounds != nil
        let nativeMain = nativePronunciation(node, skipBackground: true)
        // Preserve the legacy parenthesized-background projection when no
        // explicit background stream exists; the native stream path is exact.
        let useNativeMain = native && (!groups.isEmpty || parts.backgrounds.isEmpty)
        let main = useNativeMain ? nativeMain.text : parts.main
        if !main.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if pronunciation {
                line.pronunciation = main
                line.pronunciationWords = useNativeMain ? nativeMain.words : timedPronunciation(node, text: main, start: line.start, end: line.end)
            } else { line.translation = main }
        }
        var targets: [Int] = []
        if pronunciation, let sources = sourceBackgrounds, !groups.isEmpty {
            var used = Set<Int>()
            for (ordinal, group) in groups.enumerated() {
                let identity = group.attr("for") ?? group.attr("key") ?? group.attr("id")
                let target: Int?
                if let identity, !identity.isEmpty {
                    let matches = sources.indices.filter { index in
                        (sources[index].attr("key") ?? sources[index].attr("id"))
                            .map { $0.utf16.elementsEqual(identity.utf16) } == true
                    }
                    target = matches.count == 1 ? matches[0] : nil
                } else { target = groups.count == sources.count ? ordinal : nil }
                // A partial or duplicate mapping cannot identify the streams.
                guard let target, used.insert(target).inserted else { return }
                targets.append(target)
            }
        } else if pronunciation, let sources = sourceBackgrounds, groups.isEmpty {
            // A flattened background has no identity: assign only when unique.
            if parts.backgrounds.count == 1, sources.count == 1 { targets = [0] }
        } else { targets = Array(line.backgroundVocals.indices.prefix(parts.backgrounds.count)) }
        for (sourceIndex, target) in targets.enumerated() where sourceIndex < parts.backgrounds.count && !parts.backgrounds[sourceIndex].isEmpty {
            if pronunciation {
                if native, sourceIndex < groups.count {
                    let reading = nativePronunciation(groups[sourceIndex], skipBackground: false)
                    line.backgroundVocals[target].pronunciation = reading.text
                    line.backgroundVocals[target].pronunciationWords = reading.words
                } else {
                    line.backgroundVocals[target].pronunciation = parts.backgrounds[sourceIndex]
                    if sourceIndex < groups.count {
                        line.backgroundVocals[target].pronunciationWords = timedPronunciation(groups[sourceIndex], text: parts.backgrounds[sourceIndex],
                            start: line.backgroundVocals[target].start, end: line.backgroundVocals[target].end, background: true)
                    }
                }
            } else { line.backgroundVocals[target].translation = parts.backgrounds[sourceIndex] }
        }
    }
    private static func timedPronunciation(_ node: LyricsXMLNode, text: String, start: Double, end: Double, background: Bool = false) -> [SourceTimedWord] {
        guard node.descendants.contains(where: { $0.attr("begin") != nil }) else { return [] }
        var main: [(String, Double, Double)] = [], backing: [(String, Double, Double)] = []
        // Auxiliary-role guards are for the primary collector; a selected
        // pronunciation root is itself auxiliary and must be admitted here.
        let root = LyricsXMLNode(name: "span", attributes: node.attributes.filter { $0.key.components(separatedBy: ":").last != "role" })
        root.content = node.content
        collect(root, start: start, end: end, isBackground: background, main: &main, backing: &backing)
        let parsed = SourceLyricsParser.makeLine(background ? backing : main)
        let raw = parsed.text as NSString
        let candidates = [NSRange(location: 0, length: raw.length)] + SourceLyricsParser.matches(NSRegularExpression.escapedPattern(for: text), parsed.text).map(\.range)
        guard let clip = candidates.first(where: { raw.substring(with: $0) == text }) else { return [] }
        return parsed.words.compactMap { source in
            let range = NSIntersectionRange(source.range.nsRange, clip)
            guard range.length > 0 else { return nil }
            var word = source
            word.text = raw.substring(with: range)
            word.range = SourceUTF16Range(location: range.location - clip.location, length: range.length)
            word.syllables = source.syllables.compactMap { span in
                let range = NSIntersectionRange(span.range.nsRange, clip)
                guard range.length > 0 else { return nil }
                return SourceTimedSyllable(text: raw.substring(with: range), range: SourceUTF16Range(location: range.location - clip.location, length: range.length), start: span.start, end: span.end)
            }
            return word
        }
    }
    private static func preferredPronunciation(_ values: [(String, LyricsXMLNode)], language: String?) -> LyricsXMLNode? {
        func primary(_ value: String?) -> String? {
            value?.lowercased().replacingOccurrences(of: "_", with: "-").split(separator: "-").first.map(String.init)
        }
        let sourceLanguage = primary(language)
        let matching = values.filter { primary($0.0) == sourceLanguage }
        // A source-language mismatch is not a usable reading of this line.
        // Untagged tracks retain compatibility with older TTML extensions.
        let candidates: [(String, LyricsXMLNode)]
        if sourceLanguage == nil || ["und", "mul"].contains(sourceLanguage ?? "") { candidates = values }
        else { candidates = matching.isEmpty ? values.filter { primary($0.0) == nil } : matching }
        return (candidates.first { $0.0.lowercased().split(separator: "-").contains("latn") } ?? candidates.first)?.1
    }
    private static func isAuxiliaryRole(_ role: String) -> Bool {
        let role = role.lowercased()
        return role.contains("translation") || role.contains("roman") || role.contains("pronunciation") || role.contains("transliteration")
    }
    private static func backgroundGroups(_ node: LyricsXMLNode) -> [LyricsXMLNode] {
        var result: [LyricsXMLNode] = []
        func visit(_ child: LyricsXMLNode) {
            let role = (child.attr("role") ?? "").lowercased()
            guard !isAuxiliaryRole(role) else { return }
            if role.contains("x-bg") || role.contains("background") { result.append(child) }
            else { child.children.forEach(visit) }
        }
        node.children.forEach(visit)
        return result
    }
    private static func applyInlineAuxiliary(_ node: LyricsXMLNode, backingNodes: [LyricsXMLNode], line: inout SourceLine) {
        for auxiliary in node.descendants {
            let role = (auxiliary.attr("role") ?? "").lowercased()
            guard isAuxiliaryRole(role) else { continue }
            let text = clean(auxiliary.text).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            var ancestor = auxiliary.parent
            var backingIndex: Int?
            while let parent = ancestor, parent !== node {
                if let index = backingNodes.firstIndex(where: { $0 === parent }) { backingIndex = index; break }
                ancestor = parent.parent
            }
            if let index = backingIndex, index < line.backgroundVocals.count {
                if role.contains("translation") { line.backgroundVocals[index].translation = text }
                else {
                    line.backgroundVocals[index].pronunciation = text
                    line.backgroundVocals[index].pronunciationWords = timedPronunciation(auxiliary, text: text,
                        start: line.backgroundVocals[index].start, end: line.backgroundVocals[index].end)
                }
            } else if role.contains("translation") { line.translation = text }
            else {
                line.pronunciation = text
                line.pronunciationWords = timedPronunciation(auxiliary, text: text, start: line.start, end: line.end)
            }
        }
    }

    public static func splitBackground(_ text: String) -> (main: String, background: String?) {
        let matches = SourceLyricsParser.matches("[（(]([^（）()]*)[）)]", text)
        guard !matches.isEmpty else { return (text, nil) }
        let backing = matches.map { SourceLyricsParser.capture($0, 1, text) }.joined(separator: " ")
        let main = NSMutableString(string: text)
        for match in matches.reversed() { main.replaceCharacters(in: match.range, with: "") }
        return ((main as String).trimmingCharacters(in: .whitespaces), backing)
    }
    static func collect(_ node: LyricsXMLNode, start: Double, end: Double, isBackground: Bool, main: inout [(String, Double, Double)], backing: inout [(String, Double, Double)]) {
        let start = time(node.attr("begin")) ?? start
        let end = time(node.attr("end")) ?? (time(node.attr("dur")).map { start + $0 } ?? end)
        let role = (node.attr("role") ?? "").lowercased()
        let bg = isBackground || role.contains("x-bg") || role.contains("background")
        if isAuxiliaryRole(role) { return }
        for item in node.content {
            switch item {
            case .text(let raw):
                var ancestor: LyricsXMLNode? = node
                var preserveSpace = false
                while let value = ancestor {
                    if let space = value.attr("space") { preserveSpace = space == "preserve"; break }
                    ancestor = value.parent
                }
                let value = preserveSpace ? raw : clean(raw)
                if value.isEmpty || (!preserveSpace && raw.contains("\n") && value.trimmingCharacters(in: .whitespaces).isEmpty) { continue }
                if value.trimmingCharacters(in: .whitespaces).isEmpty {
                    if bg, !backing.isEmpty { backing[backing.count - 1].0 += value }
                    else if !bg, !main.isEmpty { main[main.count - 1].0 += value }
                    else if preserveSpace, bg { backing.append((value, start, start)) }
                    else if preserveSpace { main.append((value, start, start)) }
                } else if bg { backing.append((value, start, end)) } else { main.append((value, start, end)) }
            case .node(let child): collect(child, start: start, end: end, isBackground: bg, main: &main, backing: &backing)
            }
        }
    }
}

import Foundation

extension TtmlParser {
    struct PronunciationPart {
        var text: String = ""
        var begin: Int?
        var end: Int?
        var clockOwner: CanonicalTTMLNode?
        var isWhitespaceGap = false
    }
    final class PronunciationStream {
        var element: CanonicalTTMLNode?
        var parts: [PronunciationPart] = []
        var hasContent = false
        init(element: CanonicalTTMLNode? = nil, hasContent: Bool = false) { self.element = element; self.hasContent = hasContent }
    }
    struct Association {
        var part: PronunciationPart
        var first: Int
        var last: Int
    }
    // C# compares line and background identities using ordinal UTF-16 code units.
    struct EntryKey: Hashable { var source: [UInt16]; var language: String }
    static func attachPronunciations(_ document: CanonicalTTMLNode, context: inout Context, diagnostic: ((LyricsParseDiagnostic) -> Void)?) {
        var keyedLines: [[UInt16]: [PronunciationLine]] = [:]
        for line in context.pronunciationLines {
            if let key = lineKey(line.element), !key.isEmpty { keyedLines[Array(key.utf16), default: []].append(line) }
        }
        guard let head = document.children.first(where: { $0.isElement("head", namespace: ttmlNS) }),
              let metadata = head.children.first(where: { $0.isElement("metadata", namespace: ttmlNS) }) else { return }
        let containers = metadata.children.flatMap { node -> [CanonicalTTMLNode] in
            if node.isElement("transliterations", namespace: appleNS) { return [node] }
            if node.isElement("iTunesMetadata", namespace: appleNS) { return node.children.filter { $0.isElement("transliterations", namespace: appleNS) } }
            return []
        }
        var entryCounts: [EntryKey: Int] = [:], paragraphCounts: [[UInt16]: Int] = [:]
        for container in containers {
            for track in container.children where track.isElement("transliteration", namespace: appleNS) {
                for text in track.children where text.isElement("text", namespace: appleNS) {
                    if let key = text.attribute("for") { entryCounts[EntryKey(source: Array(key.utf16), language: inheritedLanguage(text).uppercased()), default: 0] += 1 }
                }
            }
        }
        for paragraph in document.descendantsAndSelf where paragraph.isElement("p", namespace: ttmlNS) {
            if let key = lineKey(paragraph) { paragraphCounts[Array(key.utf16), default: 0] += 1 }
        }
        var languageOrder: [String] = []
        func remember(_ language: String) { if !languageOrder.contains(where: { $0.caseInsensitiveCompare(language) == .orderedSame }) { languageOrder.append(language) } }
        for container in containers {
            for track in container.children {
                guard track.isElement("transliteration", namespace: appleNS) else { diagnostic?(pronunciationDiagnostic(.unsupportedPronunciationTrack, "Unsupported pronunciation track: \(track.expandedName).", node: track)); continue }
                remember(inheritedLanguage(track))
                for text in track.children {
                    guard text.isElement("text", namespace: appleNS) else { diagnostic?(pronunciationDiagnostic(.unsupportedPronunciationEntry, "Unsupported pronunciation entry: \(text.expandedName).", node: text)); continue }
                    guard let key = text.attribute("for"), !key.isEmpty, let matches = keyedLines[Array(key.utf16)] else { diagnostic?(pronunciationDiagnostic(.unknownLineKey, "Unknown pronunciation line key: \(text.attribute("for") ?? "<missing>").", node: text)); continue }
                    guard matches.count == 1, paragraphCounts[Array(key.utf16), default: 0] <= 1 else { diagnostic?(pronunciationDiagnostic(.ambiguousLineKey, "Ambiguous pronunciation line key: \(key).", node: text)); continue }
                    let language = inheritedLanguage(text)
                    guard entryCounts[EntryKey(source: Array(key.utf16), language: language.uppercased()), default: 0] <= 1 else { diagnostic?(pronunciationDiagnostic(.duplicatePronunciationEntry, "Duplicate pronunciation entry for \(key) / \(language).", node: text)); continue }
                    remember(language)
                    let source = matches[0], streams = readPronunciationStreams(text, diagnostic: diagnostic)
                    if streams[0].hasContent || streams.count == 1 {
                        source.line.isFull = true
                        associateStream(source.line, syllables: source.line.leaves, stream: streams[0], language: language, key: key, diagnostic: diagnostic)
                    }
                    attachBackground(source, streams: Array(streams.dropFirst()), language: language, key: key, diagnostic: diagnostic)
                }
            }
        }
        for source in context.pronunciationLines {
            setDefaultLanguage(source.line, sourceLanguage: inheritedLanguage(source.element), order: languageOrder)
            if let sub = source.line.subLine { setDefaultLanguage(sub, sourceLanguage: inheritedLanguage(source.element), order: languageOrder) }
        }
    }
    private static func pronunciationDiagnostic(_ code: LyricsParseDiagnostic.Code, _ message: String, node: CanonicalTTMLNode) -> LyricsParseDiagnostic {
        let entry = node.ancestorsAndSelf.first { $0.isElement("text", namespace: appleNS) }
        return .init(code: code, message: message, lineKey: entry?.attribute("for"),
                     language: inheritedLanguage(node), elementName: node.expandedName)
    }
    static func inheritedLanguage(_ element: CanonicalTTMLNode) -> String {
        element.ancestorsAndSelf.compactMap { $0.attribute("lang", namespace: xmlNS) }.first.map(trim) ?? ""
    }
    static func isBackgroundSpan(_ element: CanonicalTTMLNode) -> Bool {
        (element.isElement("span", namespace: ttmlNS) || element.isElement("span", namespace: appleNS)) &&
            (element.attribute("role", namespace: metadataNS) ?? element.attribute("role"))?.caseInsensitiveCompare("x-bg") == .orderedSame
    }
    private static func associateStream(_ line: ParsedLine, syllables: [Leaf], stream: PronunciationStream, language: String, key: String, diagnostic: ((LyricsParseDiagnostic) -> Void)?) {
        if let associations = planAssociation(line, syllables: syllables, stream: stream) {
            for association in associations {
                if association.first == association.last {
                    syllables[association.first].value.pronunciations.append([association.part.text], for: language)
                } else if let group = pronunciationGroup(line, syllables: syllables, first: association.first, last: association.last, create: true) {
                    group.pronunciations.append([association.part.text], for: language)
                }
            }
        } else {
            line.wholePronunciations[language] = stream.parts.isEmpty ? [""] : stream.parts.map(\.text)
            if syllables.count > 1 { diagnostic?(.init(code: .unassignedPronunciation, message: "Pronunciation for \(key) / \(language) could not be associated uniquely in source order; the complete line was retained.", lineKey: key, language: language)) }
        }
    }
    private static func attachBackground(_ source: PronunciationLine, streams: [PronunciationStream], language: String, key: String, diagnostic: ((LyricsParseDiagnostic) -> Void)?) {
        guard !streams.isEmpty else { return }
        guard let sub = source.line.subLine else { diagnostic?(.init(code: .missingSourceBackground, message: "Pronunciation background has no source background for \(key).", lineKey: key, language: language)); return }
        sub.isFull = true
        let finalLeaves = sub.leaves
        var mapped: [(PronunciationStream, [Leaf])] = [], used = Set<ObjectIdentifier>(), ambiguous = false
        for stream in streams {
            let identity = stream.element?.attribute("for") ?? stream.element?.attribute("key", namespace: appleNS) ?? stream.element?.attribute("id", namespace: xmlNS)
            let group: SourceBackground?
            if let identity, !identity.isEmpty {
                let matches = source.backgroundGroups.filter { ($0.element.attribute("key", namespace: appleNS) ?? $0.element.attribute("id", namespace: xmlNS)).map { $0.utf16.elementsEqual(identity.utf16) } == true }
                group = matches.count == 1 ? matches[0] : nil
            } else if streams.count == source.backgroundGroups.count { group = source.backgroundGroups[mapped.count] }
            else { group = nil }
            guard let group, used.insert(ObjectIdentifier(group.element)).inserted else { ambiguous = true; mapped.append((stream, [])); continue }
            var target: [Leaf] = []
            if finalLeaves.count == source.backgroundSyllables.count {
                target = group.syllables.compactMap { leaf in source.backgroundSyllables.firstIndex(where: { $0 === leaf }).map { finalLeaves[$0] } }
            } else if source.backgroundGroups.count == 1 { target = finalLeaves }
            if target.isEmpty { ambiguous = true }
            mapped.append((stream, target))
        }
        if ambiguous || mapped.contains(where: { planAssociation(sub, syllables: $0.1, stream: $0.0) == nil }) {
            let whole = PronunciationStream(hasContent: true); whole.parts = streams.flatMap(\.parts)
            associateStream(sub, syllables: [], stream: whole, language: language, key: key + " background", diagnostic: diagnostic)
            diagnostic?(.init(code: .ambiguousBackgroundGroups, message: "Pronunciation background groups for \(key) could not be associated uniquely; complete background text was retained.", lineKey: key, language: language))
            return
        }
        for (stream, syllables) in mapped { associateStream(sub, syllables: syllables, stream: stream, language: language, key: key + " background", diagnostic: diagnostic) }
    }
    private static func planAssociation(_ line: ParsedLine, syllables: [Leaf], stream: PronunciationStream) -> [Association]? {
        guard !syllables.isEmpty, !(syllables.count > 1 && stream.parts.isEmpty) else { return nil }
        var result: [Association] = [], previousFirst = -1, previousLast = -1
        for part in stream.parts.isEmpty ? [PronunciationPart()] : stream.parts {
            guard let (first, last) = pronunciationTarget(syllables, part: part), !(first <= previousLast && (first != previousFirst || last != previousLast)) else { return nil }
            if first != last && !canRepresentGroup(line, syllables: syllables, first: first, last: last) { return nil }
            result.append(Association(part: part, first: first, last: last)); previousFirst = first; previousLast = last
        }
        return result
    }
    private static func pronunciationTarget(_ syllables: [Leaf], part: PronunciationPart) -> (Int, Int)? {
        if syllables.count == 1 { return (0, 0) }
        guard let begin = part.begin, let end = part.end, end >= begin else { return nil }
        let single = syllables.indices.filter { begin >= syllables[$0].value.startTime && end <= syllables[$0].value.endTime }
        if single.count > 1 { return nil }
        if let target = single.first { return (target, target) }
        var match: (Int, Int)?
        guard syllables.count > 1 else { return nil }
        for first in 0..<(syllables.count - 1) where syllables[first].value.startTime == begin {
            var ordered = syllables[first].value.endTime >= syllables[first].value.startTime
            for last in (first + 1)..<syllables.count {
                ordered = ordered && syllables[last].value.startTime >= syllables[last - 1].value.endTime && syllables[last].value.endTime >= syllables[last].value.startTime
                if !ordered { break }
                if syllables[last].value.endTime != end { continue }
                if syllables.indices.contains(where: { ($0 < first || $0 > last) && syllables[$0].value.startTime < end && syllables[$0].value.endTime > begin }) { continue }
                if match != nil { return nil }; match = (first, last)
            }
        }
        return match
    }
    private static func sameLeaves(_ lhs: [Leaf], _ rhs: [Leaf]) -> Bool { lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { $0 === $1 } }
    private static func canRepresentGroup(_ line: ParsedLine, syllables: [Leaf], first: Int, last: Int) -> Bool {
        guard let units = line.units else { return false }
        let children = Array(syllables[first...last])
        if units.contains(where: { if case .group(let group) = $0 { return sameLeaves(group.leaves, children) }; return false }) { return true }
        guard let index = units.firstIndex(where: { if case .leaf(let leaf) = $0 { return leaf === children[0] }; return false }), index + children.count <= units.count else { return false }
        return zip(units[index..<(index + children.count)], children).allSatisfy { unit, child in if case .leaf(let leaf) = unit { return leaf === child }; return false }
    }
    private static func pronunciationGroup(_ line: ParsedLine, syllables: [Leaf], first: Int, last: Int, create: Bool) -> Group? {
        guard let units = line.units else { return nil }
        let children = Array(syllables[first...last])
        if let group = units.compactMap({ unit -> Group? in if case .group(let group) = unit { return group }; return nil }).first(where: { sameLeaves($0.leaves, children) }) { return group }
        guard create, canRepresentGroup(line, syllables: syllables, first: first, last: last), let index = units.firstIndex(where: { if case .leaf(let leaf) = $0 { return leaf === children[0] }; return false }) else { return nil }
        let group = Group(children)
        line.units?.replaceSubrange(index..<(index + children.count), with: [.group(group)])
        return group
    }
    private static func setDefaultLanguage(_ line: ParsedLine, sourceLanguage: String, order: [String]) {
        guard line.isFull else { return }
        let languages = line.pronunciations.keys, primary = sourceLanguage.components(separatedBy: "-")[0]
        let matching = languages.filter { !primary.isEmpty && ($0.components(separatedBy: "-").first ?? "").caseInsensitiveCompare(primary) == .orderedSame }
        let candidates = matching.isEmpty ? languages : matching
        func latin(_ language: String) -> Bool { language.components(separatedBy: "-").contains { $0.caseInsensitiveCompare("Latn") == .orderedSame } }
        func position(_ language: String) -> Int { order.firstIndex { $0.caseInsensitiveCompare(language) == .orderedSame } ?? Int.max }
        line.pronunciationLanguage = candidates.enumerated().sorted {
            if latin($0.element) != latin($1.element) { return latin($0.element) }
            let left = position($0.element), right = position($1.element)
            return left == right ? $0.offset < $1.offset : left < right
        }.first?.element
    }
    private static func readPronunciationStreams(_ text: CanonicalTTMLNode, diagnostic: ((LyricsParseDiagnostic) -> Void)?) -> [PronunciationStream] {
        let main = PronunciationStream(); var streams = [main]
        let unsupported = text.ancestorsAndSelf.contains { node in node.attribute("timeContainer").map { $0.caseInsensitiveCompare("par") != .orderedSame } ?? false }
        if unsupported { diagnostic?(pronunciationDiagnostic(.unsupportedTimeContainer, "Unsupported pronunciation time container; its text was retained.", node: text)) }
        readPronunciationNodes(text.content, parent: text, stream: main, streams: &streams, begin: nil, end: nil, clockOwner: nil, background: false, unsupportedTiming: unsupported, diagnostic: diagnostic)
        for stream in streams {
            for index in stream.parts.indices.reversed() where stream.parts[index].isWhitespaceGap {
                if index > 0 { stream.parts[index - 1].text += stream.parts[index].text; stream.parts.remove(at: index) }
                else if stream.parts.count > 1 { stream.parts[1].text = stream.parts[0].text + stream.parts[1].text; stream.parts.remove(at: 0) }
            }
        }
        return streams
    }
    private static func readPronunciationNodes(_ nodes: [CanonicalTTMLNode.Content], parent: CanonicalTTMLNode, stream: PronunciationStream, streams: inout [PronunciationStream], begin: Int?, end: Int?, clockOwner: CanonicalTTMLNode?, background: Bool, unsupportedTiming: Bool, diagnostic: ((LyricsParseDiagnostic) -> Void)?) {
        for node in nodes {
            switch node {
            case .other: continue
            case .text(let value), .cdata(let value):
                stream.hasContent = true
                addPart(stream, text: value, begin: begin, end: end, clockOwner: clockOwner, whitespaceGap: trim(value).isEmpty && !parent.children.isEmpty)
            case .element(let element):
                let recognized = element.namespace == ttmlNS || element.namespace == appleNS
                if recognized && element.localName == "br" {
                    stream.hasContent = true; addPart(stream, text: "\n", begin: begin, end: end, clockOwner: clockOwner); continue
                }
                let isSpan = recognized && element.localName == "span", isBackground = background || isBackgroundSpan(element)
                let target: PronunciationStream
                if !background && isBackground { target = PronunciationStream(element: element, hasContent: true); streams.append(target) }
                else { target = stream }
                var nextBegin = begin, nextEnd = end, nextOwner = clockOwner, nextUnsupported = unsupportedTiming
                if isSpan {
                    if nextOwner == nil { nextOwner = element }
                    if element.attribute("begin") != nil || element.attribute("end") != nil {
                        nextOwner = element
                        if let begin = element.attribute("begin") { nextBegin = pronunciationTime(begin) }
                        if let end = element.attribute("end") { nextEnd = pronunciationTime(end) }
                        if nextBegin == nil || nextEnd == nil || (nextBegin != nil && nextEnd! < nextBegin!) { diagnostic?(pronunciationDiagnostic(.invalidPronunciationInterval, "Invalid or incomplete pronunciation interval; its text was retained.", node: element)) }
                    }
                    if let container = element.attribute("timeContainer"), container.caseInsensitiveCompare("par") != .orderedSame {
                        nextUnsupported = true; nextOwner = element; diagnostic?(pronunciationDiagnostic(.unsupportedTimeContainer, "Unsupported pronunciation time container; its text was retained.", node: element))
                    }
                } else { diagnostic?(pronunciationDiagnostic(.unsupportedPronunciationWrapper, "Unsupported pronunciation wrapper: \(element.expandedName).", node: element)) }
                if nextUnsupported { nextBegin = nil; nextEnd = nil }
                if element.content.isEmpty {
                    target.hasContent = true; addPart(target, text: "", begin: nextBegin, end: nextEnd, clockOwner: nextOwner)
                } else {
                    readPronunciationNodes(element.content, parent: element, stream: target, streams: &streams, begin: nextBegin, end: nextEnd, clockOwner: nextOwner, background: isBackground, unsupportedTiming: nextUnsupported, diagnostic: diagnostic)
                }
                if !isBackground { stream.hasContent = true }
            }
        }
    }
    private static func addPart(_ stream: PronunciationStream, text: String, begin: Int?, end: Int?, clockOwner: CanonicalTTMLNode?, whitespaceGap: Bool = false) {
        if let last = stream.parts.last, last.clockOwner === clockOwner, last.begin == begin, last.end == end, last.isWhitespaceGap == whitespaceGap { stream.parts[stream.parts.count - 1].text += text }
        else { stream.parts.append(PronunciationPart(text: text, begin: begin, end: end, clockOwner: clockOwner, isWhitespaceGap: whitespaceGap)) }
    }
    static func pronunciationTime(_ raw: String?) -> Int? {
        guard var value = raw.map(trim), !value.isEmpty else { return nil }
        func number(_ value: String) -> Double? {
            guard !value.isEmpty, value.allSatisfy({ $0 == "." || $0.isASCII && $0.isNumber }), let result = Double(value), result.isFinite else { return nil }; return result
        }
        let milliseconds: Double
        if value.lowercased().hasSuffix("ms") {
            guard let parsed = number(String(value.dropLast(2))) else { return nil }; milliseconds = parsed
        } else {
            if value.lowercased().hasSuffix("s") { value.removeLast() }
            let parts = value.components(separatedBy: ":")
            guard parts.count <= 3 else { return nil }
            var seconds = 0.0
            for (index, part) in parts.enumerated() {
                guard let component = number(part), !(parts.count > 1 && index > 0 && component >= 60), !(index < parts.count - 1 && component != component.rounded(.towardZero)) else { return nil }
                seconds = seconds * 60 + component
            }
            milliseconds = seconds * 1000
        }
        guard milliseconds.isFinite, milliseconds >= 0, milliseconds <= Double(Int32.max) else { return nil }
        return Int(milliseconds.rounded(.toNearestOrAwayFromZero))
    }
}

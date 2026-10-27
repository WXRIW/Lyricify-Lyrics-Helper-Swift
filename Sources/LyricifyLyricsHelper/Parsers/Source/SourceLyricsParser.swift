// Native Swift adaptation of Lyricify Lyrics Helper (Apache-2.0); see NOTICE.
import Foundation

public enum SourceLyricsParser {
    public static func parse(data: Data, format: SourceLyricsFormat = .auto) throws -> SourceDocument {
        guard data.count <= 8 * 1024 * 1024 else { throw LyricsDecodingError.tooLarge }
        if data.starts(with: Data("krc1".utf8)) { return try parse(string: LyricsCrypto.decodeKRC(data), format: .krc) }
        let encodings: [String.Encoding] = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) ? [.utf16, .utf8] : [.utf8, .utf16]
        guard let text = encodings.compactMap({ String(data: data, encoding: $0) }).first else { throw LyricsDecodingError.invalidFormat("text encoding") }
        return try parse(string: text, format: format)
    }
    public static func parse(string: String, format: SourceLyricsFormat = .auto) throws -> SourceDocument {
        let result = try parseUnnormalized(string: string, format: format)
        guard !result.lines.isEmpty || result.isInstrumental else { throw LyricsDecodingError.emptyLyrics }
        return result
    }
    /// Provider row attributes must be applied before timed empty separators
    /// are removed, otherwise their source indices no longer match lyric rows.
    /// `standardizeYrc` opts into Fusion's YRC leaf cleanup. The default keeps
    /// source text and timing intact for raw parsing and round-trip exports.
    /// `lrcPlaybackTiming` opts into canonical LRC offset semantics for source
    /// rows that match a canonical timestamp location. Unmatched rows retain
    /// their source projection. The default keeps raw timestamps unchanged.
    public static func parseUnnormalized(string: String, format: SourceLyricsFormat = .auto,
                                         standardizeYrc: Bool = false, lrcPlaybackTiming: Bool = false) throws -> SourceDocument {
        guard string.utf8.count <= 8 * 1024 * 1024 else { throw LyricsDecodingError.tooLarge }
        let text = string.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{feff}")))
        guard !text.isEmpty else { throw LyricsDecodingError.emptyLyrics }
        let resolved = format == .auto ? detect(text) : format
        var result: SourceDocument
        switch resolved {
        case .ttml: result = try SourceTTMLParser.parse(text)
        case .spotify: result = try parseSpotify(json(text))
        case .musixmatch: result = try parseMusixmatch(json(text))
        case .auto:
            result = try parseJSONEnvelope(json(text), standardizeYrc: standardizeYrc)
        case .plainText:
            result = SourceDocument(lines: text.components(separatedBy: .newlines).filter { !$0.isEmpty }.enumerated().map { SourceLine(id: "plain-\($0.offset)", text: $0.element, start: 0, end: 0) }, isSynced: false)
        default:
            // The YRC optimizer must see trailing space leaves before any text
            // trimming. Default raw parsing retains its existing contract.
            result = try parseText(standardizeYrc && resolved == .yrc ? string : text,
                                   format: resolved, standardizeYrc: standardizeYrc, lrcPlaybackTiming: lrcPlaybackTiming)
        }
        guard !result.lines.isEmpty || result.isInstrumental else { throw LyricsDecodingError.emptyLyrics }
        return identified(result, input: text)
    }
    static func parseTTMLProjection(_ root: LyricsXMLNode, input: String) throws -> SourceDocument {
        let result = try SourceTTMLParser.parse(root: root)
        guard !result.lines.isEmpty || result.isInstrumental else { throw LyricsDecodingError.emptyLyrics }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{feff}")))
        return identified(result, input: text)
    }
    private static func identified(_ document: SourceDocument, input: String) -> SourceDocument {
        var result = document
        result.id = LyricsCrypto.md5(Data(input.utf8)).lowercased()
        func identified(_ line: SourceLine, path: String) -> SourceLine {
            var value = line; value.id = result.id + ":" + path
            value.backgroundVocals = value.backgroundVocals.enumerated().map { identified($0.element, path: path + ".bg." + String($0.offset)) }
            return value
        }
        result.lines = result.lines.enumerated().map { identified($0.element, path: String($0.offset)) }
        return result
    }
    public static func detect(_ string: String) -> SourceLyricsFormat {
        let value = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("<") && (value.contains("<tt") || value.contains("<tt:") || value.contains("<?xml") && !value.contains("LyricContent")) { return .ttml }
        if value.contains("LyricContent=") { return .qrc }
        if value.contains("[type:LyricifyLines]") { return .lyl }
        if value.contains("[type:LyricifySyllable]") { return .lys }
        if value.hasPrefix("{") || value.hasPrefix("[") && value.contains("\"time\"") {
            if let object = try? json(value), object["lyrics"] is [String: Any], ((object["lyrics"] as? [String: Any])?["lines"] != nil) { return .spotify }
            if let object = try? json(value), object["message"] != nil { return .musixmatch }
            if let object = try? json(value), object["lyrics"] is [[String: Any]] { return .auto }
            // Recognizable but malformed provider JSON must reach JSON
            // validation, rather than being displayed as ordinary lyric text.
            if !matches(#""(?:yrc|klyric|ttml|lrc|richsync_body|message|lyrics)"\s*:"#, value).isEmpty { return .auto }
        }
        if firstCapture("(?m)^\\[\\d+\\].*?\\(\\d+,\\d+\\)", value) != nil || matches("(?m)^\\[\\d+\\].*?\\(\\d+,\\d+\\)", value).count > 0 { return .lys }
        if !matches("(?m)^\\[-?\\d+,-?\\d+\\]<\\d+,\\d+,\\d+>", value).isEmpty { return .krc }
        if !matches("(?m)^\\[-?\\d+,-?\\d+\\]\\(\\d+,\\d+,\\d+\\)", value).isEmpty { return .yrc }
        if !matches("(?m)^\\[-?\\d+,-?\\d+\\].*?\\(\\d+,\\d+\\)", value).isEmpty { return .qrc }
        if !matches("(?m)^\\[-?\\d+,-?\\d+\\]", value).isEmpty { return .lyl }
        if !matches("\\[\\d+:\\d+(?:[.:]\\d+)?\\]", value).isEmpty { return .lrc }
        return .plainText
    }
    static func parseText(_ input: String, format: SourceLyricsFormat, standardizeYrc: Bool = false,
                          lrcPlaybackTiming: Bool = false) throws -> SourceDocument {
        var text = input
        if format == .qrc {
            if text.contains("LyricContent=") {
                text = try qrcEmbeddedText(text)
            } else if !text.contains("[") && text.allSatisfy({ $0.isHexDigit || $0.isWhitespace }) {
                return try parseUnnormalized(string: LyricsCrypto.decodeQRC(text), format: .qrc)
            }
        }
        if format == .krc, !text.contains("[") {
            guard let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { throw LyricsDecodingError.invalidFormat("KRC") }
            text = try LyricsCrypto.decodeKRC(data)
        }
        if format == .yrc, let object = try? json(text), object["yrc"] != nil { return try parseJSONEnvelope(object, standardizeYrc: standardizeYrc) }
        var doc = SourceDocument(lines: [])
        var background: [Bool?] = []
        var explicitMainSides = Set<SourceAlignment>()
        var krcLanguage: String?
        var sourceTimestampLocations: [Int] = [], rowLocation = 0
        for raw in text.components(separatedBy: .newlines) {
            let currentRowLocation = rowLocation
            rowLocation += raw.utf16.count + 1
            let line = format == .yrc && standardizeYrc
                ? String(raw.drop(while: { $0.isWhitespace || $0 == "\u{feff}" }))
                : raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if let m = matches("^\\[([a-zA-Z]+):(.*)\\]$", line).first {
                let key = capture(m, 1, line).lowercased(), value = capture(m, 2, line)
                switch key {
                case "ti": doc.title = value; case "ar": doc.artist = value
                // LRC's `by` identifies the file creator, not the songwriter.
                // It must never be promoted to the on-screen Written By credit.
                case "by": break
                case "au", "writer", "songwriter":
                    if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { doc.authors.append(value) }
                case "offset": doc.sourceOffset = -(Double(value) ?? 0) / 1000
                case "language": krcLanguage = value
                default: break
                }
                continue
            }
            if format == .yrc, let credit = try? json(line), let items = credit["c"] as? [[String: Any]] {
                let title = items.map { ($0["tx"] as? String) ?? "" }.joined()
                doc.lines.append(SourceLine(text: title, start: number(credit["t"]) / 1000, end: 0, isMetadata: true)); background.append(false); continue
            }
            if format == .lrc {
                let stamps = matches("\\[(\\d+):(\\d+(?:[.:]\\d+)?)\\]", line)
                guard let last = stamps.last else { continue }
                let content = (line as NSString).substring(from: NSMaxRange(last.range)).trimmingCharacters(in: .whitespaces)
                for stamp in stamps {
                    let start = (Double(capture(stamp, 1, line)) ?? 0) * 60 + (Double(capture(stamp, 2, line).replacingOccurrences(of: ":", with: ".")) ?? 0)
                    doc.lines.append(SourceLine(text: content, start: start, end: 0)); background.append(false)
                    let trimOffset = (raw as NSString).range(of: line, options: .literal).location
                    sourceTimestampLocations.append(currentRowLocation + trimOffset + stamp.range.location)
                }
                continue
            }
            guard let header = matches("^\\[(-?\\d+)(?:,(-?\\d+))?\\]", line).first else { continue }
            let a = number(capture(header, 1, line)), b = number(capture(header, 2, line))
            let body = (line as NSString).substring(from: NSMaxRange(header.range))
            if format == .lyl {
                doc.lines.append(SourceLine(text: body, start: a / 1000, end: b / 1000)); background.append(false); continue
            }
            var pieces: [(String, Double, Double)] = []
            if format == .lys || format == .qrc {
                for m in matches("(.*?)\\((-?\\d+),(-?\\d+)\\)", body) {
                    let start = number(capture(m, 2, body)) / 1000
                    pieces.append((capture(m, 1, body), start, start + max(0, number(capture(m, 3, body))) / 1000))
                }
            } else if format == .krc {
                for m in matches("<(-?\\d+),(-?\\d+),\\d+>(.*?)(?=<[-0-9]+,[-0-9]+,\\d+>|$)", body) {
                    let start = (a + number(capture(m, 1, body))) / 1000
                    pieces.append((capture(m, 3, body), start, start + max(0, number(capture(m, 2, body))) / 1000))
                }
            } else if format == .yrc {
                for m in matches("\\((-?\\d+),(-?\\d+),\\d+\\)(.*?)(?=\\([-0-9]+,[-0-9]+,\\d+\\)|$)", body) {
                    let start = number(capture(m, 1, body)) / 1000
                    pieces.append((capture(m, 3, body), start, start + max(0, number(capture(m, 2, body))) / 1000))
                }
            }
            guard !pieces.isEmpty else { continue }
            if format == .yrc, standardizeYrc { Yrc.standardizeYrcLyrics(&pieces) }
            var parsed = makeLine(pieces)
            // Keep source row indices available for provider attributes even
            // when standardization removes every leaf in a blank separator.
            if pieces.isEmpty { parsed.start = a / 1000; parsed.end = (a + max(0, b)) / 1000 }
            if format == .lys && header.range(at: 2).location == NSNotFound {
                guard let property = Int(exactly: a) else { throw LyricsDecodingError.invalidFormat("LYS line property") }
                parsed.alignment = property % 3 == 2 ? .trailing : .leading
                background.append(property >= 6 ? true : property >= 3 ? false : nil)
                if property >= 3, property < 6, property % 3 != 0 { explicitMainSides.insert(parsed.alignment) }
            } else { background.append(nil) }
            doc.lines.append(parsed)
        }
        if format == .lrc && lrcPlaybackTiming {
            // The compatible parser owns offset recognition, arithmetic and
            // row emission. Keep the global offset as the host's coordinate
            // basis; individual starts cancel it and preserve effective time.
            let projection = try LrcParser.playbackLines(text)
            doc.sourceOffset = -Double(projection.offset) / 1000
            let events = Dictionary(projection.events.map { ($0.timestampLocation, $0.effectiveTime) }, uniquingKeysWith: { first, _ in first })
            for (index, location) in sourceTimestampLocations.enumerated() where index < doc.lines.count {
                guard let effective = events[location] else { continue }
                doc.lines[index].start = Double(effective) / 1000 - doc.sourceOffset
            }
        }
        if let krcLanguage, let bytes = Data(base64Encoded: krcLanguage), let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any], let content = object["content"] as? [[String: Any]] {
            for item in content {
                guard let lines = item["lyricContent"] as? [[String]] else { continue }
                for (index, words) in lines.enumerated() where index < doc.lines.count {
                    if number(item["type"]) == 1 { doc.lines[index].translation = words.joined(separator: " ") }
                    else { doc.lines[index].romanization = words.joined(separator: " ") }
                }
            }
        }
        if format == .lys || format == .qrc {
            // Explicit flags win. Infer only isolated bracketed lines, never a run of
            // parenthetical lead vocals or a second background on an occupied line.
            var i = 1
            while i < doc.lines.count {
                if background[i] == true {
                    doc.lines[i - 1].backgroundVocals.append(doc.lines.remove(at: i))
                    background.remove(at: i)
                } else { i += 1 }
            }
            func bracketed(_ line: SourceLine) -> Bool {
                (line.text.hasPrefix("(") || line.text.hasPrefix("（")) && (line.text.hasSuffix(")") || line.text.hasSuffix("）"))
            }
            func mainLine(_ index: Int) -> Bool {
                background[index] == false || background[index] == nil && !bracketed(doc.lines[index])
            }
            i = 1
            while i < doc.lines.count {
                if background[i] == nil, bracketed(doc.lines[i]), mainLine(i - 1), doc.lines[i - 1].backgroundVocals.isEmpty,
                   i + 1 == doc.lines.count || mainLine(i + 1) {
                    doc.lines[i - 1].backgroundVocals.append(doc.lines.remove(at: i))
                    background.remove(at: i)
                } else { i += 1 }
            }
        }
        if explicitMainSides.count == 2 { doc.vocalistCount = 2 }
        return doc
    }
    public static func qrcEmbeddedText(_ text: String) throws -> String {
        // .NET XmlDocument preserves these newlines; Foundation normalizes XML
        // attribute whitespace. Character references preserve the lyric rows.
        let repaired = NSMutableString(string: text)
        for match in matches(#"(?s)LyricContent\s*=\s*"(.*?)"\s*(?:/>|>)"#, text).reversed() {
            let content = capture(match, 1, text).replacingOccurrences(of: "\r", with: "&#13;").replacingOccurrences(of: "\n", with: "&#10;").replacingOccurrences(of: "\t", with: "&#9;")
            repaired.replaceCharacters(in: match.range(at: 1), with: content)
        }
        let root = try LyricsXMLTree.parse(repaired as String)
        guard let lyrics = root.descendants.first(where: { $0.attributes["LyricContent"] != nil })?.attributes["LyricContent"] else { throw LyricsDecodingError.invalidFormat("QRC XML") }
        return lyrics
    }
    public static func makeLine(_ pieces: [(String, Double, Double)], alignment: SourceAlignment = .leading) -> SourceLine {
        var text = "", words: [SourceTimedWord] = []
        for (value, start, end) in pieces where !value.isEmpty {
            let range = SourceUTF16Range(location: text.utf16.count, length: value.utf16.count)
            let syllable = SourceTimedSyllable(text: value, range: range, start: start, end: max(start, end))
            let combine = words.last.map { last in
                !last.text.hasSuffix(" ") && !value.hasPrefix(" ") && last.text.unicodeScalars.last.map(isLatinWord) == true && value.unicodeScalars.first.map(isLatinWord) == true
            } ?? false
            if combine {
                let i = words.count - 1
                words[i].text += value; words[i].range.length += range.length; words[i].end = max(words[i].end, end); words[i].syllables.append(syllable)
            } else { words.append(SourceTimedWord(text: value, range: range, start: start, end: max(start, end), syllables: [syllable])) }
            text += value
        }
        return SourceLine(text: text, start: pieces.map(\.1).min() ?? 0, end: pieces.map(\.2).max() ?? 0, words: words, alignment: alignment)
    }
    private static func isLatinWord(_ scalar: Unicode.Scalar) -> Bool { scalar.value < 0x2E80 && !CharacterSet.whitespacesAndNewlines.contains(scalar) }
    private static func isEmptyRow(_ line: SourceLine) -> Bool {
        line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && line.backgroundVocals.allSatisfy { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    public static func mergingAuxiliary(_ document: SourceDocument, translation: String? = nil, romanization: String? = nil, pronunciation: String? = nil) throws -> SourceDocument {
        var doc = document
        for (raw, romanized) in [(translation, false), (pronunciation ?? romanization, true)] {
            guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let additional: SourceDocument
            do { additional = try parse(string: raw, format: .auto) }
            catch let error as LyricsDecodingError {
                switch error {
                case .emptyLyrics, .invalidFormat: continue
                default: throw error
                }
            }
            var matchedMain = Set<Int>()
            var populatedBacking = Set<String>()
            // Plain sidecars follow the visible display order, even when the
            // main rows must stay unnormalized for provider boundary indices.
            var plainMatches: [Int: Int] = [:]
            if !additional.isSynced {
                let order = doc.isSynced ? doc.lines.indices.sorted {
                    doc.lines[$0].start == doc.lines[$1].start ? $0 < $1 : doc.lines[$0].start < doc.lines[$1].start
                } : Array(doc.lines.indices)
                for index in order where !isEmptyRow(doc.lines[index]) {
                    plainMatches[index] = plainMatches.count
                }
            }
            func valid(_ text: String?) -> String? {
                guard let text, !text.isEmpty, text != "//" else { return nil }
                return text
            }
            for i in doc.lines.indices {
                let line = doc.lines[i]
                guard !isEmptyRow(line) else { continue }
                let match: Int?
                if !additional.isSynced { match = plainMatches[i].flatMap { $0 < additional.lines.count ? $0 : nil } }
                else {
                    match = additional.lines.indices.min(by: {
                        abs(additional.lines[$0].start + additional.sourceOffset - line.start - doc.sourceOffset) <
                        abs(additional.lines[$1].start + additional.sourceOffset - line.start - doc.sourceOffset)
                    }).flatMap {
                        abs(additional.lines[$0].start + additional.sourceOffset - line.start - doc.sourceOffset) <= 0.6 ? $0 : nil
                    }
                }
                guard let match, let value = valid(additional.lines[match].text) else { continue }
                matchedMain.insert(match)
                // Quick Export/provider sidecars can carry one backing subtitle
                // in the lead's parentheses, just like TTML subtitle metadata.
                let split = line.backgroundVocals.count == 1 && additional.lines[match].backgroundVocals.isEmpty
                    ? SourceTTMLParser.splitBackground(value) : (main: value, background: nil)
                if romanized { doc.lines[i].romanization = split.main } else { doc.lines[i].translation = split.main }
                if let backing = valid(split.background) {
                    if romanized { doc.lines[i].backgroundVocals[0].romanization = backing }
                    else { doc.lines[i].backgroundVocals[0].translation = backing }
                    populatedBacking.insert("\(i)-0")
                }
                if !additional.isSynced {
                    for j in doc.lines[i].backgroundVocals.indices where j < additional.lines[match].backgroundVocals.count {
                        guard let value = valid(additional.lines[match].backgroundVocals[j].text) else { continue }
                        if romanized { doc.lines[i].backgroundVocals[j].romanization = value }
                        else { doc.lines[i].backgroundVocals[j].translation = value }
                    }
                }
            }
            guard additional.isSynced else { continue }
            // Match remaining timed sidecar rows (and explicit child rows) to
            // the backing vocals' own clock. A lead subtitle is never reused
            // as a missing backing subtitle, even within the 0.6 s tolerance.
            let candidates = additional.lines.enumerated().flatMap { index, line in
                (matchedMain.contains(index) ? [] : [line]) + line.backgroundVocals
            }.filter { valid($0.text) != nil }
            var backingRows: [(parent: Int, child: Int)] = []
            for i in doc.lines.indices {
                for j in doc.lines[i].backgroundVocals.indices where !populatedBacking.contains("\(i)-\(j)") {
                    backingRows.append((i, j))
                }
            }
            // Prefer the closest subtitle, but allow reassignment when that
            // choice would leave a later backing vocal without its only match.
            var ownerByCandidate: [Int: Int] = [:]
            var candidateByBacking: [Int: Int] = [:]
            for start in backingRows.indices {
                var queue = [start], visited = Set([start]), cursor = 0
                var predecessor: [Int: (backing: Int, candidate: Int)] = [:]
                var endpoint: (backing: Int, candidate: Int)?
                while cursor < queue.count && endpoint == nil {
                    let backing = queue[cursor]; cursor += 1
                    let row = backingRows[backing]
                    let time = doc.lines[row.parent].backgroundVocals[row.child].start + doc.sourceOffset
                    let choices = candidates.indices.filter {
                        abs(candidates[$0].start + additional.sourceOffset - time) <= 0.6
                    }.sorted {
                        let lhs = abs(candidates[$0].start + additional.sourceOffset - time)
                        let rhs = abs(candidates[$1].start + additional.sourceOffset - time)
                        return lhs == rhs ? $0 < $1 : lhs < rhs
                    }
                    for candidate in choices {
                        if let owner = ownerByCandidate[candidate] {
                            if visited.insert(owner).inserted {
                                predecessor[owner] = (backing, candidate)
                                queue.append(owner)
                            }
                        } else { endpoint = (backing, candidate); break }
                    }
                }
                guard var path = endpoint else { continue }
                while true {
                    ownerByCandidate[path.candidate] = path.backing
                    candidateByBacking[path.backing] = path.candidate
                    guard let previous = predecessor[path.backing] else { break }
                    path = previous
                }
            }
            for (backing, candidate) in candidateByBacking {
                let row = backingRows[backing], value = candidates[candidate].text
                if romanized { doc.lines[row.parent].backgroundVocals[row.child].romanization = value }
                else { doc.lines[row.parent].backgroundVocals[row.child].translation = value }
            }
        }
        return doc
    }
    static func json(_ string: String) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: Data(string.utf8)) as? [String: Any] else {
            throw LyricsDecodingError.invalidFormat("JSON")
        }
        return object
    }
    static func matches(_ pattern: String, _ string: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: string, range: NSRange(location: 0, length: string.utf16.count))
    }
    static func capture(_ result: NSTextCheckingResult, _ index: Int, _ string: String) -> String {
        guard index < result.numberOfRanges, result.range(at: index).location != NSNotFound else { return "" }
        return (string as NSString).substring(with: result.range(at: index))
    }
    static func firstCapture(_ pattern: String, _ text: String) -> String? { matches(pattern, text).first.map { capture($0, $0.numberOfRanges > 1 ? 1 : 0, text) } }
    static func number(_ value: Any?) -> Double { if let n = value as? NSNumber { return n.doubleValue }; return Double(value as? String ?? "") ?? 0 }
}

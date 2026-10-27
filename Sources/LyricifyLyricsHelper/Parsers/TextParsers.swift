import Foundation

enum ParseUtilities {
    static let whitespace = CharacterSet(charactersIn: "\u{0009}\u{000a}\u{000b}\u{000c}\u{000d} \u{0085}\u{00a0}\u{1680}\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}\u{200a}\u{2028}\u{2029}\u{202f}\u{205f}\u{3000}")
    static func trim(_ value: String) -> String { value.trimmingCharacters(in: whitespace) }
    static func int32(_ value: String) -> Int32? { Int32(trim(value)) }
    static func rows(_ input: String) -> [String] { input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n") }
    static func groups(_ pattern: String, _ text: String) -> [[String]] {
        SourceLyricsParser.matches(pattern, text).map { match in (0..<match.numberOfRanges).map { SourceLyricsParser.capture(match, $0, text) } }
    }
    static func integer(_ value: String) throws -> Int {
        guard let number = int32(value) else { throw LyricsDecodingError.invalidFormat("32-bit millisecond value") }; return Int(number)
    }
    static func end(_ start: Int, _ duration: Int) throws -> Int {
        Int(Int32(truncatingIfNeeded: start) &+ Int32(truncatingIfNeeded: duration))
    }
    static func check(_ input: String) throws { guard input.utf8.count <= 8 * 1024 * 1024 else { throw LyricsDecodingError.tooLarge } }
    static func data(type: LyricsTypes, sync: SyncTypes = .syllableSynced, rows: inout [String], krc: Bool = false, onOffset: ((Int, Int) -> Void)? = nil) -> (LyricsData, Int) {
        var metadata = TrackMetadata(), attributes: [LyricsAttribute] = [], offset = 0, hash: String?
        var rowIndex = 0
        while let first = rows.first {
            let line = trim(first)
            guard line.hasPrefix("["), line.hasSuffix("]"), let colon = line.firstIndex(of: ":") else { break }
            let key = String(line[line.index(after: line.startIndex)..<colon]), value = String(line[line.index(after: colon)..<line.index(before: line.endIndex)])
            switch key { case "ar": metadata.artist = value; case "al": metadata.album = value; case "ti": metadata.title = value; case "length": if let duration = int32(value) { metadata.durationMs = Int(duration) }; case "offset": if let parsed = int32(value) { offset = Int(parsed); onOffset?(rowIndex, offset) }; default: break }
            if krc && key == "hash" { hash = value } else { attributes.append(.init(key: key, value: value)) }
            rows.removeFirst(); rowIndex += 1
        }
        return (LyricsData(file: .init(type: type, syncTypes: sync, additionalInfo: krc ? .krc(.init(attributes: attributes, hash: hash)) : .general(.init(attributes: attributes))), trackMetadata: metadata), offset)
    }
    /// Tracks the same row preprocessing used by the canonical metadata parsers,
    /// retaining original UTF-16 positions for accepted declarations only.
    static func metadataOffsetObserver(_ input: String, type: LyricsRawTypes, observer: ((NSRange, Int) -> Void)?) -> ((Int, Int) -> Void)? {
        guard let observer else { return nil }
        var units = Array(input.utf16), positions = Array(0..<input.utf16.count)
        if type == .lyricifyLines {
            let marker = Array("[type:LyricifyLines]".utf16)
            var output: [UInt16] = [], mapped: [Int] = [], index = 0
            while index < units.count {
                if index + marker.count <= units.count && units[index..<(index + marker.count)].elementsEqual(marker) { index += marker.count }
                else { output.append(units[index]); mapped.append(positions[index]); index += 1 }
            }
            units = output; positions = mapped
        }
        if type == .krc {
            let indexes = units.indices.filter { units[$0] != 13 }
            positions = indexes.map { positions[$0] }; units = indexes.map { units[$0] }
        } else {
            let original = String(decoding: units, as: UTF16.self) as NSString
            let trimmed = trim(original as String)
            let range = original.range(of: trimmed, options: .literal)
            if range.location != NSNotFound {
                let indexes = range.location..<(range.location + range.length)
                units = Array(units[indexes]); positions = Array(positions[indexes])
            }
        }
        var rows: [NSRange] = [], start = 0
        for end in 0...units.count where end == units.count || units[end] == 10 {
            defer { start = end + 1 }
            let text = String(decoding: units[start..<end], as: UTF16.self)
            if type == .krc && !text.hasPrefix("[") { continue }
            let trimmed = trim(text), local = (text as NSString).range(of: trimmed, options: .literal)
            if !trimmed.isEmpty, local.location != NSNotFound {
                let lower = start + local.location, upper = lower + local.length - 1
                rows.append(NSRange(location: positions[lower], length: positions[upper] - positions[lower] + 1))
            } else { rows.append(NSRange(location: NSNotFound, length: 0)) }
        }
        return { row, value in if rows.indices.contains(row), rows[row].location != NSNotFound { observer(rows[row], value) } }
    }

    static func shifted(_ lines: [Line], _ offset: Int) throws -> [Line] {
        lines.map { $0.mapTimes(recursive: false) { Int(Int32(truncatingIfNeeded: $0) &- Int32(truncatingIfNeeded: offset)) } }
    }

}

public enum LrcParser {
    public static func parseLyrics(_ input: String) throws -> [LineInfo] {
        try parseStateMachine(input, includeAttributes: false).lines
    }
    public static func parse(_ input: String) throws -> LyricsData { try parse(input, onOffset: nil) }
    static func parse(_ input: String, onOffset: ((NSRange, Int) -> Void)?) throws -> LyricsData {
        let parsed = try parseStateMachine(input, includeAttributes: true, onOffset: onOffset)
        return LyricsData(file: .init(type: .lrc, syncTypes: .lineSynced), lines: parsed.lines.map(Line.line), trackMetadata: parsed.metadata)
    }
    /// Row order is needed by hosts that apply provider metadata before sorting.
    /// Times retain the canonical parser's offset and Int32 semantics.
    struct PlaybackEvent {
        var timestampLocation: Int
        var effectiveTime: Int
    }
    static func playbackLines(_ input: String) throws -> (events: [PlaybackEvent], offset: Int) {
        var offset = 0, events: [PlaybackEvent] = []
        _ = try parseStateMachine(input, includeAttributes: true, onOffset: { _, value in offset = value },
                                  onLine: { events.append($0) })
        return (events, offset)
    }
    private enum State { case none, awaitingState, awaitingStateLyric, attribute, attributeContent, timestamp, possiblyLyric, lyric }
    private enum TimestampPart { case none, minutes, seconds, milliseconds }
    /// A UTF-16 state machine follows the C# parser's stream behavior, including
    /// adjacent tags, text containing timestamps, metadata between lyric rows,
    /// empty EOF rows and its unchecked 32-bit timestamp arithmetic.
    private static func parseStateMachine(_ input: String, includeAttributes: Bool, onOffset: ((NSRange, Int) -> Void)? = nil,
                                          onLine: ((PlaybackEvent) -> Void)? = nil) throws -> (lines: [LineInfo], metadata: TrackMetadata) {
        try ParseUtilities.check(input)
        let units = Array(input.utf16)
        var lines: [LineInfo] = [], metadata = TrackMetadata()
        var state = State.none, part = TimestampPart.none
        var stateStart = 0, cache: Int32 = 0, timestamp: Int32 = 0, offset: Int32 = 0
        var timestamps: [Int32] = [], timestampLocations: [Int] = [], timestampLocation = 0
        var attributeName = "", attributeStart = 0
        var reachesEnd = false, lastIsLineBreak = false, index = 0
        func text(_ lower: Int, _ upper: Int) -> String { String(decoding: units[lower..<upper], as: UTF16.self) }
        func emit(_ upper: Int) {
            let lyric = ParseUtilities.trim(text(stateStart + 1, upper))
            for (position, time) in timestamps.enumerated() {
                if time == -1 { break } // Sentinel used by the reference buffer.
                let effective = Int(time &- offset)
                onLine?(PlaybackEvent(timestampLocation: timestampLocations[position], effectiveTime: effective))
                lines.append(.init(text: lyric, startTime: effective))
            }
        }
        while index < units.count {
            defer { index += 1 }
            let unit = units[index]
            if state == .lyric {
                if unit != 10 && unit != 13 && index + 1 < units.count { continue }
                if index + 1 < units.count {
                    emit(index)
                    if units[index + 1] == 10 || units[index + 1] == 13 { index += 1 }
                    state = .none
                    continue
                }
                reachesEnd = true
                lastIsLineBreak = unit == 10 || unit == 13
            }
            if reachesEnd && state == .lyric {
                emit(index + (lastIsLineBreak ? 0 : 1))
                continue
            }
            switch state {
            case .possiblyLyric:
                if unit == 91 { state = .awaitingStateLyric }
                else { index -= 1; state = .lyric }
            case .none:
                timestamps.removeAll(keepingCapacity: true)
                timestampLocations.removeAll(keepingCapacity: true)
                if unit == 91 { state = .awaitingState }
            case .awaitingState, .awaitingStateLyric:
                if unit >= 48 && unit <= 57 {
                    timestampLocation = index - 1
                    state = .timestamp; part = .minutes; stateStart = index; timestamp = 0; index -= 1
                } else if state == .awaitingStateLyric {
                    state = .lyric; stateStart = index - 2
                } else { state = .attribute; stateStart = index; attributeStart = index - 1 }
            case .attribute:
                if unit == 58 {
                    if includeAttributes { attributeName = text(stateStart, index); stateStart = index + 1 }
                    state = .attributeContent
                }
            case .attributeContent:
                if unit == 93 {
                    if includeAttributes {
                        let value: String
                        if attributeName == "offset" { offset = cache; cache = 0; value = String(offset); onOffset?(NSRange(location: attributeStart, length: index - attributeStart + 1), Int(offset)) }
                        else { value = text(stateStart, index) }
                        switch attributeName {
                        case "ar": metadata.artist = value
                        case "al": metadata.album = value
                        case "ti": metadata.title = value
                        case "length": if let duration = ParseUtilities.int32(value) { metadata.durationMs = Int(duration) }
                        default: break
                        }
                        attributeName = ""
                    }
                    state = .none
                } else if includeAttributes && attributeName == "offset" {
                    cache = (cache &* 10) &+ (Int32(unit) &- 48)
                }
            case .timestamp:
                if part == .milliseconds {
                    if unit != 93 { cache = (cache &* 10) &+ (Int32(unit) &- 48); continue }
                    let digits = index - stateStart - 1
                    let factor: Int32 = digits > 3 ? 0 : digits == 3 ? 1 : digits == 2 ? 10 : digits == 1 ? 100 : 1000
                    timestamp = timestamp &+ (cache &* factor)
                    timestamps.append(timestamp); timestampLocations.append(timestampLocation); part = .none; cache = 0; stateStart = index; timestamp = 0; state = .possiblyLyric
                    continue
                }
                switch unit {
                case 58, 46:
                    if part == .minutes { timestamp = (timestamp &+ cache) &* 60; cache = 0; part = .seconds }
                    else if part == .seconds { timestamp = (timestamp &+ cache) &* 1000; stateStart = index; cache = 0; part = .milliseconds }
                    else { throw LyricsDecodingError.invalidFormat("LRC timestamp state") }
                case 93:
                    timestamps.append((timestamp &+ cache) &* 1000); timestampLocations.append(timestampLocation)
                    cache = 0; stateStart = index; timestamp = 0; state = .possiblyLyric; part = .none
                default: cache = (cache &* 10) &+ (Int32(unit) &- 48)
                }
            case .lyric: break
            }
        }
        lines.sort { ($0.startTime ?? 0) < ($1.startTime ?? 0) }
        return (lines, metadata)
    }
}

public enum LyricifyLinesParser {
    public static func parse(_ input: String) throws -> LyricsData { try parse(input, onOffset: nil) }
    static func parse(_ input: String, onOffset: ((NSRange, Int) -> Void)?) throws -> LyricsData {
        try ParseUtilities.check(input)
        var rows = ParseUtilities.trim(input.replacingOccurrences(of: "[type:LyricifyLines]", with: "")).components(separatedBy: "\n")
        var (data, offset) = ParseUtilities.data(type: .lyricifyLines, sync: .lineSynced, rows: &rows, onOffset: ParseUtilities.metadataOffsetObserver(input, type: .lyricifyLines, observer: onOffset))
        data.lines = try parseLyrics(rows, offset: offset).map(Line.line); return data
    }
    public static func parseLyrics(_ rows: [String], offset: Int? = nil) throws -> [LineInfo] {
        var output: [LineInfo] = []
        for row in rows {
            guard row.hasPrefix("["), let comma = row.firstIndex(of: ","), let bracket = row.firstIndex(of: "]"), comma < bracket,
                  let start = ParseUtilities.int32(String(row[row.index(after: row.startIndex)..<comma])),
                  let end = ParseUtilities.int32(String(row[row.index(after: comma)..<bracket])) else { continue }
            output.append(.init(text: ParseUtilities.trim(String(row[row.index(after: bracket)...])),
                startTime: Int(start &- Int32(truncatingIfNeeded: offset ?? 0)), endTime: Int(end &- Int32(truncatingIfNeeded: offset ?? 0))))
        }
        return output
    }
}

public enum QrcParser {
    public static func parse(_ input: String) throws -> LyricsData { try parse(input, onOffset: nil) }
    static func parse(_ input: String, onOffset: ((NSRange, Int) -> Void)?) throws -> LyricsData {
        try ParseUtilities.check(input)
        var rows = ParseUtilities.trim(input).components(separatedBy: "\n")
        var (data, offset) = ParseUtilities.data(type: .qrc, rows: &rows, onOffset: ParseUtilities.metadataOffsetObserver(input, type: .qrc, observer: onOffset))
        data.lines = try parseLyrics(rows, offset: offset); return data
    }
    public static func parseLyrics(_ rows: [String], offset: Int? = nil) throws -> [Line] {
        try ParseUtilities.shifted(rows.map { .syllable(try parseLyricsLine($0)) }, offset ?? 0)
    }
    public static func parseLyricsLine(_ input: String) throws -> SyllableLineInfo {
        let text = input.firstIndex(of: "]").map { String(input[input.index(after: $0)...]) } ?? input
        let values = try ParseUtilities.groups(#"([^\n]*?)\((\d+),(\d+)\)"#, text).map { group -> Syllable in
            let start = try ParseUtilities.integer(group[2]), duration = try ParseUtilities.integer(group[3])
            return .syllable(.init(text: group[1], startTime: start, endTime: try ParseUtilities.end(start, duration)))
        }
        return .init(syllables: values)
    }
}

public enum LyricifySyllableParser {
    public struct SyllableLineInfoWithSubLineState: Codable, Hashable, Sendable {
        public var line: SyllableLineInfo
        public var isBackgroundVocals: Bool?
        public init(line: SyllableLineInfo = .init(), isBackgroundVocals: Bool? = nil) { self.line = line; self.isBackgroundVocals = isBackgroundVocals }
        public var isBracketedLyrics: Bool { (line.text.hasPrefix("(") || line.text.hasPrefix("（")) && (line.text.hasSuffix(")") || line.text.hasSuffix("）")) }
    }
    public static func parse(_ input: String) throws -> LyricsData { try parse(input, onOffset: nil) }
    static func parse(_ input: String, onOffset: ((NSRange, Int) -> Void)?) throws -> LyricsData {
        try ParseUtilities.check(input)
        var rows = ParseUtilities.trim(input).components(separatedBy: "\n")
        // The reference parser reports QRC in File.Type, including LYS input.
        var (data, offset) = ParseUtilities.data(type: .qrc, rows: &rows, onOffset: ParseUtilities.metadataOffsetObserver(input, type: .lyricifySyllable, observer: onOffset))
        data.lines = try parseLyrics(rows, offset: offset); return data
    }
    public static func parseLyrics(_ rows: [String], offset: Int? = nil) throws -> [Line] {
        try ParseUtilities.shifted(setBackgroundVocalsInfo(try rows.map(parseLyricsLine)), offset ?? 0)
    }
    public static func parseLyricsLine(_ input: String) throws -> SyllableLineInfoWithSubLineState {
        var line = try QrcParser.parseLyricsLine(input), background: Bool?
        if let end = input.firstIndex(of: "]"), end > input.startIndex {
            let raw = String(input[input.index(after: input.startIndex)..<end])
            if !raw.isEmpty, raw.utf16.allSatisfy({ $0 >= 48 && $0 <= 57 }), let property = Int32(raw) {
            if property >= 6 { background = true } else if property >= 3 { background = false }
            line.alignment = LyricsAlignment(rawValue: Int(property % 3)) ?? .unspecified
            }
        }
        return .init(line: line, isBackgroundVocals: background)
    }
    public static func setBackgroundVocalsInfo(_ input: [SyllableLineInfoWithSubLineState]) -> [Line] {
        var list = input, index = 1
        while index < list.count {
            if list[index].isBackgroundVocals == true { list[index - 1].line.subLine = .syllable(list[index].line); list.remove(at: index) } else { index += 1 }
        }
        func isMain(_ line: SyllableLineInfoWithSubLineState) -> Bool { line.isBackgroundVocals == false || line.isBackgroundVocals == nil && !line.isBracketedLyrics }
        index = 1
        while index < list.count {
            // Bounds-safe equivalent; reference accidentally indexes Count at EOF.
            if list[index].isBackgroundVocals == nil, list[index].isBracketedLyrics, isMain(list[index - 1]), list[index - 1].line.subLine == nil,
               index + 1 == list.count || isMain(list[index + 1]) {
                list[index - 1].line.subLine = .syllable(list[index].line); list.remove(at: index)
            } else { index += 1 }
        }
        return list.map { .syllable($0.line) }
    }
}

public enum KrcParser {
    public static func parse(_ input: String) throws -> LyricsData { try parse(input, onOffset: nil) }
    static func parse(_ input: String, onOffset: ((NSRange, Int) -> Void)?) throws -> LyricsData {
        try ParseUtilities.check(input)
        var rows = krcRows(input).filter { $0.hasPrefix("[") }
        var (data, offset) = ParseUtilities.data(type: .krc, rows: &rows, krc: true, onOffset: ParseUtilities.metadataOffsetObserver(input, type: .krc, observer: onOffset))
        var lines = try parseLyrics(rows, offset: offset)
        if KrcTranslationParser.checkKrcTranslation(input), let translations = try KrcTranslationParser.getTranslationFromKrc(input) {
            for index in lines.indices where index < translations.count {
                lines[index].translations = translations[index] == "//" || translations[index].isEmpty ? [:] : ["zh": translations[index]]
            }
        }
        data.lines = lines; return data
    }
    public static func parseLyrics(_ input: String) throws -> [Line] {
        var lines = try parseLyrics(krcRows(input).filter { $0.utf16.count >= 5 && $0.range(of: #"^\[\d"#, options: .regularExpression) != nil })
        if KrcTranslationParser.checkKrcTranslation(input), let translations = try KrcTranslationParser.getTranslationFromKrc(input) {
            for index in lines.indices where index < translations.count { lines[index].translations = translations[index] == "//" || translations[index].isEmpty ? [:] : ["zh": translations[index]] }
        }
        return lines
    }
    public static func parseLyrics(_ rows: [String], offset: Int? = nil) throws -> [Line] {
        try ParseUtilities.shifted(rows.filter { $0.hasPrefix("[") }.map { .syllable(try parseLyricsLine($0)) }, offset ?? 0)
    }
    private static func krcRows(_ input: String) -> [String] {
        input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
    }
    public static func parseLyricsLine(_ row: String) throws -> SyllableLineInfo {
        guard let bracket = row.firstIndex(of: "]"), bracket > row.startIndex else { throw LyricsDecodingError.invalidFormat("KRC line") }
        let header = row[row.index(after: row.startIndex)..<bracket].components(separatedBy: ",")
        let lineStart = try ParseUtilities.integer(header[0])
        let words = row[row.index(after: bracket)...].components(separatedBy: ",0>")
        guard let first = words.first, !first.isEmpty else { throw LyricsDecodingError.invalidFormat("KRC word timing") }
        func timing(_ text: String) throws -> (Int, Int) {
            let fields = text.components(separatedBy: ",")
            guard fields.count >= 2 else { throw LyricsDecodingError.invalidFormat("KRC word timing") }
            return (try ParseUtilities.integer(fields[0]), try ParseUtilities.integer(fields[1]))
        }
        var (start, duration) = try timing(String(first.dropFirst()))
        var syllables: [Syllable] = []
        for word in words.dropFirst() {
            let delimiter = word.lastIndex(of: "<")
            let text = delimiter.map { String(word[..<$0]) } ?? word
            let begin = try ParseUtilities.end(lineStart, start)
            syllables.append(.syllable(.init(text: text, startTime: begin, endTime: try ParseUtilities.end(begin, duration))))
            if let delimiter { (start, duration) = try timing(String(word[word.index(after: delimiter)...])) }
        }
        return .init(syllables: syllables)
    }

}

public enum KrcTranslationParser {
    public static func checkKrcTranslation(_ input: String) -> Bool {
        guard let raw = try? getTranslationRawFromKrc(input), let content = raw["content"].arrayValue else { return false }; return !content.isEmpty
    }
    public static func getTranslationRawFromKrc(_ input: String) throws -> JSONValue? {
        guard let language = ParseUtilities.groups(#"\[language:([^\]]*)\]"#, input).first?[1] else { return nil }
        let compact = language.filter { ![" ", "\t", "\r", "\n"].contains($0) }
        guard let data = Data(base64Encoded: compact) else { throw LyricsDecodingError.invalidFormat("KRC language Base64") }
        if data.isEmpty { return nil }
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }
    public static func getTranslationFromKrc(_ input: String) throws -> [String]? {
        guard let raw = try getTranslationRawFromKrc(input), let translation = raw["content"].arrayValue?.first(where: { $0["type"].intValue == 1 }), let lines = translation["lyricContent"].arrayValue else { return nil }
        var result: [String] = []
        for line in lines { guard let text = line.arrayValue?.first?.stringValue else { return nil }; result.append(text) }; return result
    }
}

public enum YrcParser {
    public static func parse(_ input: String) throws -> LyricsData {
        let parsed = try parseCreditsAndLyrics(input, includeTrailingCredits: true)
        return .init(file: .init(type: .yrc, syncTypes: parsed.hasCredits ? .mixedSynced : .syllableSynced), lines: parsed.lines, writers: parsed.writers)
    }
    public static func parseLyrics(_ input: String) throws -> [Line] {
        try parseCreditsAndLyrics(input, includeTrailingCredits: false).lines
    }
    private static func parseCreditsAndLyrics(_ input: String, includeTrailingCredits: Bool) throws -> (lines: [Line], writers: [String]?, hasCredits: Bool) {
        try ParseUtilities.check(input)
        let units = Array(input.utf16)
        var leading: [Line] = [], trailing: [Line] = [], writers: [String]?, hasCredits = false
        func credit(_ lower: Int, _ upper: Int) throws -> Line? {
            let raw = try ParserJSON.parse(String(decoding: units[lower..<upper], as: UTF16.self))
            if raw.isNull { return nil }
            let value = try JSONDecoder().decode(CreditsInfo.self, from: raw.encoded())
            guard let parts = value.credits else { throw LyricsDecodingError.invalidFormat("YRC credits array is missing") }
            if let first = parts.first {
                guard let firstText = first.text else { throw LyricsDecodingError.invalidFormat("YRC first credit text is missing") }
                if firstText.hasPrefix("作词") {
                    writers = try parts.dropFirst().filter { $0.text != "/" }.map {
                        guard let text = $0.text else { throw LyricsDecodingError.invalidFormat("YRC writer text is missing") }; return text
                    }
                }
            }
            hasCredits = true
            return .line(.init(text: parts.compactMap(\.text).joined(), startTime: value.timestamp))
        }
        var start = 0
        while start < units.count {
            if units[start] == 123 {
                let newline = units[start...].firstIndex(of: 10)
                guard let end = newline ?? (includeTrailingCredits ? nil : units.count) else { throw LyricsDecodingError.invalidFormat("YRC credit row requires a newline") }
                if let value = try credit(start, end) { leading.append(value) }
                start = end + 1
            } else if units[start] == 10 || units[start] == 13 { start += 1 }
            else { break }
        }
        var end = units.count - 1
        while end >= 0 && (units[end] == 10 || units[end] == 13) { end -= 1 }
        while end >= 0 {
            if units[end] == 125 {
                let lineStart = units[...end].lastIndex(of: 10).map { $0 + 1 } ?? 0
                if includeTrailingCredits, let value = try credit(lineStart, end + 1) { trailing.append(value) }
                end = lineStart - 2
            } else if units[end] == 10 || units[end] == 13 { end -= 1 }
            else { break }
        }
        if !includeTrailingCredits && end < start { end = start - 1 }
        guard start <= units.count, end + 1 >= start else { throw LyricsDecodingError.invalidFormat("YRC credit/body bounds") }
        let body = try parseOnlyLyrics(String(decoding: units[start..<(end + 1)], as: UTF16.self))
        return (leading + body + trailing.reversed(), writers, hasCredits)
    }
    private enum State { case none, lyricTimestamp, wordTimestamp, lyricDuration, wordDuration, wordUnknownItem, possiblyLyricDuration, possiblyWordDuration, possiblyLyricTimestamp, possiblyWordTimestamp, lyric }
    public static func parseOnlyLyrics(_ input: String) throws -> [Line] {
        try ParseUtilities.check(input)
        let units = Array(input.utf16)
        var lines: [Line] = [], syllables: [Syllable] = [], text: [UInt16] = []
        var builder: Int32 = 0, wordStart: Int32 = 0, wordDuration: Int32 = 0
        var state = State.none, reachesEnd = false, index = 0
        func isNumber(_ unit: UInt16) -> Bool { Unicode.Scalar(UInt32(unit))?.properties.numericType != nil }
        func appendWord() { syllables.append(.syllable(.init(text: String(decoding: text, as: UTF16.self), startTime: Int(wordStart), endTime: Int(wordStart &+ wordDuration)))) }
        func appendLine() { lines.append(.syllable(.init(syllables: syllables))); syllables.removeAll(keepingCapacity: true); text.removeAll(keepingCapacity: true) }
        while index < units.count {
            defer { index += 1 }
            let unit = units[index]
            if unit == 10 || unit == 13 || index + 1 == units.count {
                if index + 1 < units.count {
                    if units[index + 1] == 10 || units[index + 1] == 13 { index += 1 }
                    appendWord(); appendLine(); state = .none; continue
                }
                reachesEnd = true
            }
            // Punctuation is syntax unless followed by a non-number while in
            // lyric state. At EOF the reference still treats it as syntax.
            let literal = state == .lyric && index + 1 < units.count && !isNumber(units[index + 1])
            switch unit {
            case 91 where !literal: state = .possiblyLyricTimestamp; continue
            case 44 where !literal:
                if state == .lyricTimestamp { state = .possiblyLyricDuration; builder = 0 }
                else if state == .wordTimestamp { state = .possiblyWordDuration; wordStart = builder; builder = 0 }
                else { state = .wordUnknownItem; wordDuration = builder; builder = 0 }
                continue
            case 93 where !literal: state = .none; builder = 0; continue
            case 40 where !literal:
                if state == .lyric { appendWord(); text.removeAll(keepingCapacity: true) }
                state = .possiblyWordTimestamp; continue
            case 41 where !literal: state = .lyric; continue
            default: break
            }
            switch state {
            case .possiblyLyricTimestamp:
                if isNumber(unit) { state = .lyricTimestamp }; builder = (builder &* 10) &+ (Int32(unit) &- 48)
            case .possiblyWordTimestamp:
                if isNumber(unit) { state = .wordTimestamp }; builder = (builder &* 10) &+ (Int32(unit) &- 48)
            case .possiblyLyricDuration:
                if isNumber(unit) { state = .lyricDuration }; builder = (builder &* 10) &+ (Int32(unit) &- 48)
            case .possiblyWordDuration:
                if isNumber(unit) { state = .wordDuration }; builder = (builder &* 10) &+ (Int32(unit) &- 48)
            case .lyricTimestamp, .wordTimestamp, .lyricDuration, .wordDuration:
                builder = (builder &* 10) &+ (Int32(unit) &- 48)
            case .lyric:
                if !(reachesEnd && (unit == 10 || unit == 13)) { text.append(unit) }
            default: break
            }
            if reachesEnd { appendWord(); appendLine() }
        }
        return lines
    }
}

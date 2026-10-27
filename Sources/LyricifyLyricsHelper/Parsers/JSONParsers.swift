import Foundation

public struct SpotifySyllableItem: Codable, Hashable, Sendable {
    public var startTimeMs: String?
    public var endTimeMs: String?
    public var numChars: String?
    public var startTime: Int { ParseUtilities.int32(startTimeMs ?? "").map(Int.init) ?? 0 }
    public var endTime: Int { ParseUtilities.int32(endTimeMs ?? "").map(Int.init) ?? 0 }
    public var charsCount: Int { ParseUtilities.int32(numChars ?? "").map(Int.init) ?? 0 }
    public init(startTimeMs: String? = nil, endTimeMs: String? = nil, numChars: String? = nil) {
        self.startTimeMs = startTimeMs; self.endTimeMs = endTimeMs; self.numChars = numChars
    }
}
public struct SpotifyLyricsLine: Codable, Hashable, Sendable {
    public var startTimeMs: String?
    public var endTimeMs: String?
    public var words: String
    public var syllables: [SpotifySyllableItem]?
    public var startTime: Int { ParseUtilities.int32(startTimeMs ?? "").map(Int.init) ?? 0 }
    public var endTime: Int { ParseUtilities.int32(endTimeMs ?? "").map(Int.init) ?? 0 }
    public init(startTimeMs: String? = nil, endTimeMs: String? = nil, words: String = "", syllables: [SpotifySyllableItem]? = nil) {
        self.startTimeMs = startTimeMs; self.endTimeMs = endTimeMs; self.words = words; self.syllables = syllables
    }
}
public struct SpotifyAlternativeItem: Codable, Hashable, Sendable {
    public var language: String?
    public var lines: [String]?
    public var isRtlLanguage: Bool?
    public init(language: String? = nil, lines: [String]? = nil, isRtlLanguage: Bool? = nil) {
        self.language = language; self.lines = lines; self.isRtlLanguage = isRtlLanguage
    }
}
public struct SpotifyLyrics: Codable, Hashable, Sendable {
    public var syncType: String?
    public var lines: [SpotifyLyricsLine]
    public var provider: String?
    public var providerLyricsId: String?
    public var providerDisplayName: String?
    public var syncLyricsUri: String?
    public var isDenseTypeface: Bool?
    public var alternatives: [SpotifyAlternativeItem]?
    public var language: String?
    public var isRtlLanguage: Bool?
    public var fullscreenAction: String?
    public init(syncType: String? = nil, lines: [SpotifyLyricsLine] = [], provider: String? = nil, providerLyricsId: String? = nil, providerDisplayName: String? = nil, syncLyricsUri: String? = nil, isDenseTypeface: Bool? = nil, alternatives: [SpotifyAlternativeItem]? = nil, language: String? = nil, isRtlLanguage: Bool? = nil, fullscreenAction: String? = nil) {
        self.syncType = syncType; self.lines = lines; self.provider = provider; self.providerLyricsId = providerLyricsId
        self.providerDisplayName = providerDisplayName; self.syncLyricsUri = syncLyricsUri; self.isDenseTypeface = isDenseTypeface
        self.alternatives = alternatives; self.language = language; self.isRtlLanguage = isRtlLanguage; self.fullscreenAction = fullscreenAction
    }
}
public struct SpotifyColors: Codable, Hashable, Sendable {
    public var background: Int
    public var text: Int
    public var highlightText: Int
    public init(background: Int = 0, text: Int = 0, highlightText: Int = 0) { self.background = background; self.text = text; self.highlightText = highlightText }
}
public struct SpotifyColorLyrics: Codable, Hashable, Sendable {
    public var lyrics: SpotifyLyrics?
    public var colors: SpotifyColors?
    public var hasVocalRemoval: Bool?
    public init(lyrics: SpotifyLyrics? = nil, colors: SpotifyColors? = nil, hasVocalRemoval: Bool? = nil) { self.lyrics = lyrics; self.colors = colors; self.hasVocalRemoval = hasVocalRemoval }
}
public struct RichSyncedLine: Codable, Hashable, Sendable {
    public struct Word: Codable, Hashable, Sendable {
        public var chars: String
        public var position: Double
        public init(chars: String = "", position: Double = 0) { self.chars = chars; self.position = position }
        enum CodingKeys: String, CodingKey { case chars = "c", position = "o" }
        public init(from decoder: Decoder) throws { try self.init(wire: JSONValue(from: decoder)) }
        init(wire value: JSONValue) throws {
            guard value.objectValue != nil, let chars = try ParserJSON.string(ParserJSON.field(value, "c")) else { throw LyricsDecodingError.invalidFormat("Musixmatch word text is missing") }
            self.chars = chars; position = try ParserJSON.floating(ParserJSON.field(value, "o"))
        }
    }
    public var timeStart: Float
    public var timeEnd: Float
    public var words: [Word]
    public var text: String?
    public init(timeStart: Float = 0, timeEnd: Float = 0, words: [Word] = [], text: String? = nil) { self.timeStart = timeStart; self.timeEnd = timeEnd; self.words = words; self.text = text }
    enum CodingKeys: String, CodingKey { case timeStart = "ts", timeEnd = "te", words = "l", text = "x" }
    public init(from decoder: Decoder) throws { try self.init(wire: JSONValue(from: decoder)) }
    init(wire value: JSONValue) throws {
        guard value.objectValue != nil else { throw LyricsDecodingError.invalidFormat("Musixmatch richsync line") }
        timeStart = Float(try ParserJSON.floating(ParserJSON.field(value, "ts")))
        timeEnd = Float(try ParserJSON.floating(ParserJSON.field(value, "te")))
        guard timeStart.isFinite, timeEnd.isFinite else { throw LyricsDecodingError.invalidFormat("Musixmatch richsync time") }
        guard let items = ParserJSON.field(value, "l").arrayValue else { throw LyricsDecodingError.invalidFormat("Musixmatch words are missing") }
        words = try items.map { try Word(wire: $0) }
        text = try ParserJSON.string(ParserJSON.field(value, "x"))
    }
}

public enum SpotifyParser {
    public static func parse(_ input: String) throws -> LyricsData? {
        try ParseUtilities.check(input)
        let value = try ParserJSON.parse(input)
        if value.isNull { return nil }
        guard value.objectValue != nil else { throw LyricsDecodingError.invalidFormat("Spotify object") }
        let lyrics = ParserJSON.field(value, "lyrics")
        if lyrics.isNull { return nil }
        guard lyrics.objectValue != nil else { throw LyricsDecodingError.invalidFormat("Spotify lyrics object") }
        guard let rawRows = ParserJSON.field(lyrics, "lines").arrayValue else { throw LyricsDecodingError.invalidFormat("Spotify lines are missing") }
        let rows = try rawRows.map { line -> SpotifyLyricsLine in
            guard line.objectValue != nil else { throw LyricsDecodingError.invalidFormat("Spotify line") }
            // Text is nonoptional in the Swift model. A missing/null source
            // field is rejected explicitly, never silently changed to empty.
            guard let words = try ParserJSON.string(ParserJSON.field(line, "words")) else { throw LyricsDecodingError.invalidFormat("Spotify words are missing") }
            let rawSyllables = ParserJSON.field(line, "syllables")
            let syllables: [SpotifySyllableItem]?
            if rawSyllables.isNull { syllables = nil }
            else {
                guard let items = rawSyllables.arrayValue else { throw LyricsDecodingError.invalidFormat("Spotify syllables") }
                syllables = try items.map { item in
                    guard item.objectValue != nil else { throw LyricsDecodingError.invalidFormat("Spotify syllable") }
                    return .init(startTimeMs: try ParserJSON.string(ParserJSON.field(item, "startTimeMs")), endTimeMs: try ParserJSON.string(ParserJSON.field(item, "endTimeMs")), numChars: try ParserJSON.string(ParserJSON.field(item, "numChars")))
                }
            }
            return .init(startTimeMs: try ParserJSON.string(ParserJSON.field(line, "startTimeMs")), endTimeMs: try ParserJSON.string(ParserJSON.field(line, "endTimeMs")), words: words, syllables: syllables)
        }
        let parsed = SpotifyLyrics(syncType: try ParserJSON.string(ParserJSON.field(lyrics, "syncType")), lines: rows)
        let sync: SyncTypes
        switch parsed.syncType { case "UNSYNCED": sync = .unsynced; case "LINE_SYNCED": sync = .lineSynced; case "SYLLABLE_SYNCED": sync = .syllableSynced; default: sync = .unknown }
        return .init(file: .init(type: .spotify, syncTypes: sync, additionalInfo: .spotify(.init(provider: try ParserJSON.string(ParserJSON.field(lyrics, "provider")), providerLyricsId: try ParserJSON.string(ParserJSON.field(lyrics, "providerLyricsId")), providerDisplayName: try ParserJSON.string(ParserJSON.field(lyrics, "providerDisplayName")), lyricsLanguage: try ParserJSON.string(ParserJSON.field(lyrics, "language"))))), lines: try parseLyrics(parsed))
    }
    public static func parseLyrics(_ lyrics: SpotifyLyrics) throws -> [Line] {
        lyrics.syncType == "UNSYNCED" ? parseUnsyncedLyrics(lyrics.lines).map(Line.line) : try parseSyncedLyrics(lyrics.lines)
    }
    public static func parseUnsyncedLyrics(_ lines: [SpotifyLyricsLine]) -> [LineInfo] { lines.map { .init(text: $0.words) } }
    public static func parseSyncedLyrics(_ lines: [SpotifyLyricsLine]) throws -> [Line] {
        try lines.map { line in
            if let syllables = line.syllables, !syllables.isEmpty {
                var offset = 0
                let text = line.words as NSString
                let parsed = try syllables.map { syllable -> Syllable in
                    let length = syllable.charsCount
                    guard length >= 0, offset <= text.length, length <= text.length - offset else { throw LyricsDecodingError.invalidFormat("Spotify UTF-16 syllable range") }
                    let part = text.substring(with: NSRange(location: offset, length: length)); offset += length
                    return .syllable(.init(text: part, startTime: syllable.startTime, endTime: syllable.endTime))
                }
                return .syllable(.init(syllables: parsed))
            }
            return .line(.init(text: line.words, startTime: line.startTime, endTime: line.endTime == 0 ? nil : line.endTime))
        }
    }
}

public enum MusixmatchParser {
    public static func parse(_ input: String, ignoreSyllable: Bool = false) throws -> LyricsData? {
        try ParseUtilities.check(input)
        let root = try ParserJSON.parse(input)
        guard root.objectValue != nil else { throw LyricsDecodingError.invalidFormat("Musixmatch object") }
        let calls = root["message"]["body"]["macro_calls"]
        guard calls.objectValue != nil else { return nil }
        func body(_ key: String) -> JSONValue? {
            let message = calls[key]["message"]
            guard case .integer(200) = message["header"]["status_code"], message["body"].objectValue != nil else { return nil }
            return message["body"]
        }
        if !ignoreSyllable, let rich = body("track.richsync.get")?["richsync"],
           let raw = try ParserJSON.string(rich["richsync_body"]), !raw.isEmpty {
            let decoded = try ParserJSON.parse(raw)
            if !decoded.isNull {
                guard let rows = decoded.arrayValue else { throw LyricsDecodingError.invalidFormat("Musixmatch richsync array") }
                let values = try rows.map { try RichSyncedLine(wire: $0) }
                func milliseconds(_ value: Double) throws -> Int {
                    guard value.isFinite, value >= Double(Int32.min), value <= Double(Int32.max) else { throw LyricsDecodingError.invalidFormat("Musixmatch milliseconds") }; return Int(value)
                }
                let lines = try values.map { line -> Line in
                    let start = try milliseconds(Double(line.timeStart * 1000))
                    let words = try line.words.enumerated().map { index, word -> Syllable in
                        let begin = try ParseUtilities.end(start, milliseconds(word.position * 1000))
                        let end = try index + 1 < line.words.count ? ParseUtilities.end(start, milliseconds(line.words[index + 1].position * 1000)) : milliseconds(Double(line.timeEnd * 1000))
                        return .syllable(.init(text: word.chars, startTime: begin, endTime: end))
                    }
                    return .syllable(.init(syllables: words))
                }
                let language = try ParserJSON.string(rich["richssync_language"].isNull ? rich["richsync_language"] : rich["richssync_language"])
                return .init(file: .init(type: .musixmatch, syncTypes: .syllableSynced), lines: lines, trackMetadata: .init(language: language.map { [$0] }))
            }
        }
        if let subtitle = body("track.subtitles.get")?["subtitle_list"].arrayValue?.first?["subtitle"],
           let raw = try ParserJSON.string(subtitle["subtitle_body"]), !raw.isEmpty {
            return .init(file: .init(type: .musixmatch, syncTypes: .lineSynced), lines: try LrcParser.parseLyrics(raw).map(Line.line), trackMetadata: .init(language: try ParserJSON.string(subtitle["subtitle_language"]).map { [$0] }))
        }
        if let value = body("track.lyrics.get"), let raw = try ParserJSON.string(value["lyrics"]["lyrics_body"]), !raw.isEmpty {
            let lines = ParseUtilities.trim(raw).components(separatedBy: "\n").map { Line.line(.init(text: $0)) }
            return .init(file: .init(type: .musixmatch, syncTypes: .unsynced), lines: lines)
        }
        return nil
    }
}

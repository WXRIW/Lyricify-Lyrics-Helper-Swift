import Foundation

public enum TypeHelper {
    public static func getLyricsTypes(_ input: String) -> LyricsRawTypes {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .unknown }
        let jsonType = LyricsTypeDetector.jsonType(input)
        if jsonType != .unknown { return jsonType }
        let xmlType = LyricsTypeDetector.xmlType(input)
        if xmlType != .unknown { return xmlType }
        if input.range(of: "[type:LyricifyLines]", options: .caseInsensitive) != nil { return .lyricifyLines }
        for type: LyricsRawTypes in [.krc, .yrc, .lyricifySyllable, .qrc, .lyricifyLines, .lrc] {
            if LyricsTypeDetector.matches(input, type: type) { return type }
        }
        return .unknown
    }
    public static func getLyricsType(_ type: LyricsRawTypes) -> LyricsTypes {
        switch type { case .qrcFull: return .qrc; case .yrcFull: return .yrc; case .appleJson: return .ttml
        default: return LyricsTypes(rawValue: type.rawValue) ?? .unknown }
    }
    public static func tryParseRawType(_ name: String?) -> LyricsRawTypes? {
        guard let name else { return nil }
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let aliases: [String: LyricsRawTypes] = [
            "lyricifysyllable": .lyricifySyllable, "lyricifylines": .lyricifyLines,
            "lrc": .lrc, "qrc": .qrc, "krc": .krc, "yrc": .yrc, "ttml": .ttml,
            "spotify": .spotify, "musixmatch": .musixmatch, "qrcfull": .qrcFull, "yrcfull": .yrcFull, "applejson": .appleJson,
            "qrc (full)": .qrcFull, "qrc (xml)": .qrcFull, "yrc (full)": .yrcFull, "yrc (json)": .yrcFull,
            "apple music (json)": .appleJson, "apple music json": .appleJson, "apple music": .appleJson,
            "lyricify line": .lyricifyLines, "lyricify lines": .lyricifyLines,
            "lyricify syllable": .lyricifySyllable, "lyricify syllables": .lyricifySyllable,
            "musixmatch (json)": .musixmatch, "musixmatch json": .musixmatch, "musixmatchjson": .musixmatch,
            "spotify (json)": .spotify, "spotify json": .spotify, "spotifyjson": .spotify
        ]
        return aliases[value]
    }
    public static func getDisplayName(_ type: LyricsRawTypes) -> String {
        switch type {
        case .unknown: return ""
        case .lyricifySyllable: return "Lyricify Syllable"
        case .lyricifyLines: return "Lyricify Lines"
        case .lrc: return "LRC"; case .qrc: return "QRC"; case .krc: return "KRC"; case .yrc: return "YRC"; case .ttml: return "TTML"
        case .spotify: return "Spotify (JSON)"; case .musixmatch: return "Musixmatch (JSON)"
        case .qrcFull: return "QRC (Full)"; case .yrcFull: return "YRC (Full)"; case .appleJson: return "Apple Music (JSON)"
        }
    }
    public static func getRawTypeDisplayName(_ name: String?) -> String {
        guard let name else { return "" }; return tryParseRawType(name).map(getDisplayName) ?? name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    public static func isLyricsType(_ input: String, type: LyricsTypes) -> Bool { type != .unknown && getLyricsType(getLyricsTypes(input)) == type }
    public static func isLyricsType(_ input: String, types: [LyricsTypes]) -> Bool {
        let type = getLyricsType(getLyricsTypes(input)); return type != .unknown && types.contains(type)
    }
}

public enum LyricsTypeDetector {
    private static let patterns: [LyricsRawTypes: String] = [
        .lrc: #"(?m)^[ \t]*(?:\[\d+:\d{1,2}(?:[.:]\d{1,3})?\])+[^\r\n]*"#,
        .lyricifyLines: #"(?m)^[ \t]*\[\d+,\d+\][^\r\n]*"#,
        .qrc: #"(?m)^[ \t]*\[\d+,\d+\][^\r\n]*\(-?\d+,\d+\)[^\r\n]*"#,
        .krc: #"(?m)^[ \t]*\[\d+,\d+\]<-?\d+,\d+,\d+>[^\r\n]*"#,
        .yrc: #"(?m)^[ \t]*\[\d+,\d+\]\(-?\d+,\d+,\d+\)[^\r\n]*"#,
        .lyricifySyllable: #"(?m)^[ \t]*\[\d+\][^\r\n]*\(-?\d+,\d+\)[^\r\n]*"#
    ]
    public static func detect(_ input: String) -> LyricsRawTypes { TypeHelper.getLyricsTypes(input) }
    public static func matches(_ input: String, type: LyricsRawTypes) -> Bool {
        if type == .lyricifyLines {
            if input.range(of: "[type:LyricifyLines]", options: .caseInsensitive) != nil { return true }
            if input.range(of: #"(?:\(-?\d+,\d+(?:,\d+)?\)|<-?\d+,\d+,\d+>)"#, options: .regularExpression) != nil { return false }
        }
        if let pattern = patterns[type] { return input.range(of: pattern, options: .regularExpression) != nil }
        if [.qrcFull, .ttml].contains(type) { return xmlType(input) == type }
        if [.yrcFull, .appleJson, .spotify, .musixmatch].contains(type) { return jsonType(input) == type }
        return false
    }
    static func jsonType(_ input: String) -> LyricsRawTypes {
        guard input.trimmingCharacters(in: .whitespacesAndNewlines).first == "{", let root = try? JSONSerialization.jsonObject(with: Data(input.utf8)) as? [String: Any] else { return .unknown }
        func get(_ obj: [String: Any]?, _ key: String) -> Any? { obj?.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.value }
        func lyricItem(_ item: [String: Any]) -> Bool {
            if let type = get(item, "type") as? String, !type.isEmpty, type.caseInsensitiveCompare("syllable-lyrics") != .orderedSame { return false }
            let attrs = get(item, "attributes") as? [String: Any]
            return ["ttml", "ttmlLocalizations"].contains { !(get(attrs, $0) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        for item in get(root, "data") as? [[String: Any]] ?? [] {
            if lyricItem(item) { return .appleJson }
            let relations = get(item, "relationships") as? [String: Any]
            let syllable = get(relations, "syllable-lyrics") as? [String: Any]
            if (get(syllable, "data") as? [[String: Any]] ?? []).contains(where: lyricItem) { return .appleJson }
        }
        if let lyrics = get(root, "lyrics") as? [String: Any], get(lyrics, "syncType") is String, get(lyrics, "lines") is [Any] { return .spotify }
        let message = get(root, "message") as? [String: Any], body = get(message, "body") as? [String: Any]
        if let calls = get(body, "macro_calls") as? [String: Any], ["track.richsync.get", "track.subtitles.get", "track.lyrics.get"].contains(where: { get(calls, $0) != nil }) { return .musixmatch }
        if let yrc = get(root, "yrc") as? [String: Any], get(yrc, "lyric") is String { return .yrcFull }
        return .unknown
    }
    static func xmlType(_ input: String) -> LyricsRawTypes {
        guard input.trimmingCharacters(in: .whitespacesAndNewlines).first == "<" else { return .unknown }
        if let root = try? LyricsXMLTree.parse(input) {
            if root.descendants.contains(where: { $0.name.caseInsensitiveCompare("Lyric_1") == .orderedSame && $0.attributes.keys.contains { $0.components(separatedBy: ":").last?.caseInsensitiveCompare("LyricContent") == .orderedSame } }) { return .qrcFull }
            if root.name.caseInsensitiveCompare("tt") == .orderedSame, root.namespaceURI == "http://www.w3.org/ns/ttml" { return .ttml }
        } else if input.range(of: #"(?i)<Lyric_1\b[^>]*\bLyricContent\s*="#, options: .regularExpression) != nil { return .qrcFull }
        return .unknown
    }
}

public extension LyricsRawTypes {
    var lyricsType: LyricsTypes { TypeHelper.getLyricsType(self) }
    var displayName: String { TypeHelper.getDisplayName(self) }
}

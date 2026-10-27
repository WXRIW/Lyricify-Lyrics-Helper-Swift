import Foundation

public enum InfoLines {
    public static func checkInfoLines(_ lyrics: LyricsData) -> [Bool] { checkInfoLines(lyrics.lines ?? [], trackInfo: lyrics.trackMetadata) }
    public static func getHeadingInfoLinesCount(_ lyrics: LyricsData) -> Int { getHeadingInfoLinesCount(lyrics.lines ?? [], trackInfo: lyrics.trackMetadata) }
    public static func getEndingInfoLinesCount(_ lyrics: LyricsData) -> Int { getEndingInfoLinesCount(lyrics.lines ?? [], trackInfo: lyrics.trackMetadata) }
    public static func checkInfoLines(_ lines: [Line], trackInfo: (any ITrackMetadata)? = nil) -> [Bool] {
        let start = getHeadingInfoLinesCount(lines, trackInfo: trackInfo), end = getEndingInfoLinesCount(lines, trackInfo: trackInfo)
        return lines.enumerated().map { index, line in index < start || index >= lines.count - end || isInfoLine(line.text, trackInfo: trackInfo) }
    }
    public static func getHeadingInfoLinesCount(_ lines: [Line], trackInfo: (any ITrackMetadata)? = nil) -> Int {
        guard !lines.isEmpty else { return 0 }
        var index = 0
        if let trackInfo {
            if looksLikeTitleAndArtistLine(lines[0].text, trackInfo: trackInfo) { index += 1 }
            else if lines.count >= 3, isInfoLine(lines[1].text, trackInfo: trackInfo) { index += 2 }
        }
        while index < lines.count {
            let text = lines[index].text
            if trim(text).isEmpty {
                if hasInfo(lines.dropFirst(index + 1), trackInfo: trackInfo) { index += 1; continue }; break
            }
            if isInfoLine(text, trackInfo: trackInfo) { index += 1; continue }
            if index + 1 < lines.count, isInfoLine(lines[index + 1].text, trackInfo: trackInfo) { index += 2; continue }
            break
        }
        return index
    }
    public static func getEndingInfoLinesCount(_ lines: [Line], trackInfo: (any ITrackMetadata)? = nil) -> Int {
        var count = 0
        for index in lines.indices.reversed() {
            let text = lines[index].text
            if trim(text).isEmpty {
                if hasInfo(lines.prefix(index).reversed(), trackInfo: trackInfo) { count += 1; continue }; break
            }
            if isInfoLine(text, trackInfo: trackInfo) { count += 1; continue }; break
        }
        return count
    }
    public static func isInfoLine(_ text: String?, trackInfo: (any ITrackMetadata)? = nil) -> Bool {
        guard let text, !trim(text).isEmpty else { return false }
        let value = trim(ChineseHelper.toSC(text.replacingOccurrences(of: "：", with: ": ")))
        if looksLikeArtistSpeakerLabel(text, trackInfo: trackInfo) { return false }
        if (value.contains("腾讯") || value.contains("TME")) && value.contains("享有") && value.contains("翻译") && value.contains("权") { return true }
        if containsAny(value, ["st:", "or:", "Lyrics:", " by:", " By:"]) { return true }
        if containsAny(value, ["er:"]) && !containsAny(value, ["Tedder:", "Bieber:"]) { return true }
        if containsAny(value, titleLineInfoDict) && (value.contains(":") || value.contains("：")) { return true }
        return ["未经", "许可", "授权", "不得", "请勿", "使用", "版权"].filter { value.contains($0) }.count >= 4
    }
    private static func hasInfo<S: Sequence>(_ lines: S, trackInfo: (any ITrackMetadata)?) -> Bool where S.Element == Line {
        var seen = 0
        for line in lines {
            if trim(line.text).isEmpty { continue }; seen += 1
            if isInfoLine(line.text, trackInfo: trackInfo) { return true }
            if seen >= 2 { break }
        }
        return false
    }
    private static func artists(_ trackInfo: (any ITrackMetadata)?) -> [String] {
        if let multi = trackInfo as? TrackMultiArtistMetadata { return multi.artists }
        if let spotify = trackInfo as? SpotifyTrackMetadata { return spotify.artists }
        return []
    }
    private static func looksLikeArtistSpeakerLabel(_ raw: String, trackInfo: (any ITrackMetadata)?) -> Bool {
        let value = trim(raw)
        guard value.hasSuffix(":") else { return false }
        return (artists(trackInfo) + [trackInfo?.artist ?? ""]).contains { !trim($0).isEmpty && (trim($0) + ":").caseInsensitiveCompare(value) == .orderedSame }
    }
    private static func looksLikeTitleAndArtistLine(_ line: String, trackInfo: any ITrackMetadata) -> Bool {
        guard !trim(line).isEmpty else { return false }
        let normalized = line.lowercased().replacingOccurrences(of: "’", with: "'")
        func normalize(_ value: String) -> String { ChineseHelper.toSC(value.lowercased(), force: true).replacingOccurrences(of: "’", with: "'") }
        let title = normalize(trackInfo.title ?? ""), artist = normalize(trackInfo.artist ?? "").replacingOccurrences(of: ", ", with: "/")
        var titleHit = !trim(title).isEmpty && normalized.contains(title)
        for separator in ["(", " - "] {
            if let range = title.range(of: separator), range.lowerBound > title.startIndex {
                let before = trim(String(title[..<range.lowerBound])); titleHit = titleHit || !before.isEmpty && normalized.contains(before)
            }
        }
        var artistHit = !trim(artist).isEmpty && normalized.contains(artist)
        let multiple = artists(trackInfo), hits = multiple.filter { artist in
            let name = normalize(artist).replacingOccurrences(of: ", ", with: "/"); return !trim(name).isEmpty && normalized.contains(name)
        }.count
        artistHit = artistHit || hits > 1 || hits == 1 && multiple.count == 1
        if titleHit && artistHit { return true }
        if let title = trackInfo.title, title.contains(" - ") {
            let first = title.lowercased().replacingOccurrences(of: "’", with: "'").components(separatedBy: " - ")[0]
            if !trim(first).isEmpty && normalized.contains(first) && normalized.contains(artist) { return true }
        }
        return StringHelper.hasChinese(trackInfo.title) && line.contains(ChineseHelper.toSC(trackInfo.title)) && line.contains(ChineseHelper.toSC(trackInfo.artist))
    }
    private static func containsAny(_ text: String, _ words: [String]) -> Bool {
        words.contains { !trim($0).isEmpty && text.range(of: $0, options: .caseInsensitive) != nil }
    }
    private static func trim(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
}

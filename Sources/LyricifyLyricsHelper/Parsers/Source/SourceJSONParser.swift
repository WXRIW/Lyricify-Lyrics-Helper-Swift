import Foundation

extension SourceLyricsParser {
    static func parseJSONEnvelope(_ object: [String: Any], standardizeYrc: Bool = false) throws -> SourceDocument {
        if let lyrics = object["lyrics"] as? [String: Any], lyrics["lines"] != nil { return try parseSpotify(object) }
        if object["message"] != nil || object["richsync_body"] != nil { return try parseMusixmatch(object) }
        // Containers retain the inner source rows until the outer parser has
        // applied provider attributes such as TitleLines and DuetProperties.
        if let data = object["data"] as? [[String: Any]], let attrs = data.first?["attributes"] as? [String: Any], let ttml = attrs["ttml"] as? String { return try parseUnnormalized(string: ttml, format: .ttml) }
        if let ttml = object["ttml"] as? String { return try parseUnnormalized(string: ttml, format: .ttml) }
        var neteaseFailure: LyricsDecodingError?
        for (key, format) in [("yrc", SourceLyricsFormat.yrc), ("klyric", .krc), ("lrc", .lrc)] {
            guard let value = object[key] as? [String: Any], let text = value["lyric"] as? String, !text.isEmpty else { continue }
            var document: SourceDocument
            do {
                document = try parseUnnormalized(string: text, format: format, standardizeYrc: standardizeYrc)
                guard usable(document) else { throw LyricsDecodingError.emptyLyrics }
            } catch let error as LyricsDecodingError {
                switch error {
                case .emptyLyrics, .invalidFormat: neteaseFailure = error; continue
                default: throw error
                }
            }
            let optimizedStarts = document.lines.map(\.start)
            if standardizeYrc, format == .yrc {
                // Fusion attaches sidecars before removing leading YRC
                // spaces. Use that original clock only for auxiliary match.
                let raw = try parseUnnormalized(string: text, format: format)
                for index in document.lines.indices { document.lines[index].start = raw.lines[index].start }
            }
            let trans = try neteaseAuxiliary(in: object, keys: key == "yrc" ? ["ytlrc", "tlyric"] : ["tlyric", "ytlrc"])
            let roman = try neteaseAuxiliary(in: object, keys: key == "yrc" ? ["yromalrc", "romalrc"] : ["romalrc", "yromalrc"])
            document = try mergingAuxiliary(document, translation: trans, romanization: roman)
            for index in document.lines.indices { document.lines[index].start = optimizedStarts[index] }
            return document
        }
        if let neteaseFailure { throw neteaseFailure }
        // Apple word-timing JSON used by older Lyricify exports.
        if let entries = object["lyrics"] as? [[String: Any]] {
            var result: [SourceLine] = []
            for entry in entries {
                if let words = entry["words"] as? [[String: Any]] {
                    var line = makeLine(words.map { ($0["word"] as? String ?? "", number($0["begin"]) / 1000, number($0["end"]) / 1000) })
                    if let sub = entry["subLineWords"] as? [[String: Any]], !sub.isEmpty { line.backgroundVocals = [makeLine(sub.map { ($0["word"] as? String ?? "", number($0["begin"]) / 1000, number($0["end"]) / 1000) })] }
                    if (entry["agent"] as? String)?.hasSuffix("2") == true { line.alignment = .trailing }
                    result.append(line)
                } else if let text = entry["lyrics"] as? String {
                    result.append(SourceLine(text: text, start: number(entry["begin"]) / 1000, end: number(entry["end"]) / 1000))
                }
            }
            return SourceDocument(lines: result, authors: object["songWriters"] as? [String] ?? [])
        }
        throw LyricsDecodingError.invalidFormat("JSON envelope")
    }
    static func parseSpotify(_ object: [String: Any]) throws -> SourceDocument {
        let lyrics = object["lyrics"] as? [String: Any] ?? object
        guard let entries = lyrics["lines"] as? [[String: Any]] else { throw LyricsDecodingError.invalidFormat("Spotify JSON") }
        let synced = (lyrics["syncType"] as? String) != "UNSYNCED"
        var lines: [SourceLine] = []
        for entry in entries {
            let text = entry["words"] as? String ?? ""
            var line = SourceLine(text: text, start: synced ? number(entry["startTimeMs"]) / 1000 : 0, end: synced ? number(entry["endTimeMs"]) / 1000 : 0)
            if synced, let syllables = entry["syllables"] as? [[String: Any]], !syllables.isEmpty {
                var offset = 0
                var pieces: [(String, Double, Double)] = []
                let string = text as NSString
                for syllable in syllables {
                    let rawLength = number(syllable["numChars"])
                    // Bound the floating source value before converting it or
                    // adding it to an offset; malformed service data must throw.
                    guard rawLength.isFinite, rawLength >= 0,
                          rawLength <= Double(string.length - offset),
                          let length = Int(exactly: rawLength) else {
                        throw LyricsDecodingError.invalidFormat("Spotify syllable ranges")
                    }
                    if length == 0 { continue }
                    let range = NSRange(location: offset, length: length)
                    // Reject a provider range that splits a Unicode surrogate pair.
                    let units = Array(text.utf16)
                    let stop = offset + length
                    guard !(offset < units.count && (0xDC00...0xDFFF).contains(units[offset])), !(stop < units.count && (0xDC00...0xDFFF).contains(units[stop])) else { throw LyricsDecodingError.invalidFormat("Spotify UTF-16 range") }
                    pieces.append((string.substring(with: range), number(syllable["startTimeMs"]) / 1000, number(syllable["endTimeMs"]) / 1000)); offset += length
                }
                if offset < string.length, !pieces.isEmpty { pieces[pieces.count - 1].0 += string.substring(from: offset) }
                if !pieces.isEmpty { line = makeLine(pieces) }
                else {
                    // Providers may encode a timed blank separator with numChars=0.
                    line.start = syllables.map { number($0["startTimeMs"]) / 1000 }.min() ?? line.start
                    line.end = syllables.map { number($0["endTimeMs"]) / 1000 }.max() ?? line.end
                }
            }
            lines.append(line)
        }
        if let alternatives = lyrics["alternatives"] as? [[String: Any]], let translated = alternatives.first? ["lines"] as? [String] {
            for i in lines.indices where i < translated.count { lines[i].translation = translated[i] }
        }
        return SourceDocument(lines: lines, source: .spotify, sourceID: lyrics["providerLyricsId"] as? String, isSynced: synced)
    }
    static func parseMusixmatch(_ object: [String: Any]) throws -> SourceDocument {
        let message = object["message"] as? [String: Any] ?? object
        let body = message["body"] as? [String: Any] ?? message
        let calls = body["macro_calls"] as? [String: Any] ?? [:]
        func call(_ name: String) -> [String: Any] {
            let msg = (calls[name] as? [String: Any])?["message"] as? [String: Any]
            let header = msg?["header"] as? [String: Any]
            if let status = header?["status_code"], number(status) != 200 { return [:] }
            return msg?["body"] as? [String: Any] ?? [:]
        }
        let rich = call("track.richsync.get")["richsync"] as? [String: Any] ?? body["richsync"] as? [String: Any] ?? object
        // A macro can contain a damaged or empty preferred representation
        // alongside usable subtitles/plain lyrics. Inspect each before selecting.
        if let raw = rich["richsync_body"] as? String,
           let entries = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [[String: Any]] {
            var lines: [SourceLine] = []
            for entry in entries {
                let start = number(entry["ts"]), end = number(entry["te"])
                let words = entry["l"] as? [[String: Any]] ?? []
                let pieces = words.enumerated().map { i, word in (word["c"] as? String ?? "", start + number(word["o"]), i + 1 < words.count ? start + number(words[i + 1]["o"]) : end) }
                if !pieces.isEmpty { lines.append(makeLine(pieces)) }
                else if let text = entry["x"] as? String { lines.append(SourceLine(text: text, start: start, end: end)) }
            }
            let document = SourceDocument(lines: lines, source: .musixmatch)
            if usable(document) { return document }
        }
        let subtitleBody = call("track.subtitles.get")
        let subtitles = subtitleBody["subtitle_list"] as? [[String: Any]] ?? body["subtitle_list"] as? [[String: Any]] ?? []
        let directSubtitle = body["subtitle"] as? [String: Any]
        for subtitle in subtitles.compactMap({ $0["subtitle"] as? [String: Any] }) + (directSubtitle.map { [$0] } ?? []) {
            guard let text = subtitle["subtitle_body"] as? String, !text.isEmpty else { continue }
            let document: SourceDocument
            if let entries = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]] {
                document = SourceDocument(lines: entries.map { SourceLine(text: $0["text"] as? String ?? "", start: number(($0["time"] as? [String: Any])?["total"]), end: 0) }, source: .musixmatch)
            } else {
                do { document = try parseUnnormalized(string: text, format: .lrc) }
                catch let error as LyricsDecodingError {
                    switch error {
                    case .emptyLyrics, .invalidFormat: continue
                    default: throw error
                    }
                }
            }
            if usable(document) { var result = document; result.source = .musixmatch; return result }
        }
        let plain = call("track.lyrics.get")["lyrics"] as? [String: Any] ?? body["lyrics"] as? [String: Any]
        if number(plain?["instrumental"]) == 1 { return SourceDocument(lines: [], source: .musixmatch, isInstrumental: true) }
        if let text = plain?["lyrics_body"] as? String, !text.isEmpty { var doc = try parseUnnormalized(string: text, format: .plainText); doc.source = .musixmatch; return doc }
        throw LyricsDecodingError.emptyLyrics
    }
    private static func usable(_ document: SourceDocument) -> Bool {
        func visible(_ line: SourceLine) -> Bool {
            !line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || line.backgroundVocals.contains(where: visible)
        }
        return document.isInstrumental || document.lines.contains(where: visible)
    }
    private static func neteaseAuxiliary(in object: [String: Any], keys: [String]) throws -> String? {
        for key in keys {
            guard let value = object[key] as? [String: Any], let raw = value["lyric"] as? String, !raw.isEmpty else { continue }
            do {
                let text = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{feff}")))
                let hasTimeTags = !matches("(?m)^[\\t ]*\\[(?:\\d|[^\\]\\r\\n]*:)", text).isEmpty
                let document = try parse(string: raw, format: hasTimeTags ? .lrc : .auto)
                if usable(document) { return raw }
            } catch let error as LyricsDecodingError {
                switch error {
                case .emptyLyrics, .invalidFormat: continue
                default: throw error
                }
            }
        }
        return nil
    }

}

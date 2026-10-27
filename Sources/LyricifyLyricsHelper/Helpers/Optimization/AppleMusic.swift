import Foundation

/// Upstream preprocessing for any source. It is opt-in and must not be confused
/// with lossless source parsing or an application's rendering projection.
public enum AppleMusic {
    public static func prepareLyrics(_ list: inout [Line]) { for index in list.indices { prepareLyrics(&list[index]) } }
    public static func prepareLyrics(_ line: inout Line) {
        if line.isSyllable { line.syllables = preparing(line.syllables) }
        if var sub = line.subLine {
            if sub.isSyllable { sub.syllables = preparing(sub.syllables) }
            removeRedundantTranslations(&sub, isBackground: true); line.subLine = sub
        }
        removeRedundantTranslations(&line, isBackground: false)
    }
    public static func prepareLyrics(_ line: inout SyllableLineInfo) { line.syllables = preparing(line.syllables) }
    private static func preparing(_ source: [Syllable]) -> [Syllable] {
        guard !source.isEmpty else { return source }
        var items = source
        items[0] = trimBoundary(items[0], start: true)
        items[items.count - 1] = trimBoundary(items[items.count - 1], start: false)
        return SyllableWordMerger.merging(items.flatMap(prepareSyllable))
    }
    private static func prepareSyllable(_ source: Syllable) -> [Syllable] {
        if case .full(let full) = source, !full.pronunciations.isEmpty {
            if full.groupPronunciations.isEmpty { return full.subItems.flatMap { prepareSyllable(.syllable($0)) } }
            var items: [SyllableInfo] = []
            for item in full.subItems {
                let prepared = prepareSyllable(.syllable(item))
                let requiresNestedGroup = prepared.contains { if case .full(let group) = $0 { return !group.groupPronunciations.isEmpty }; return false }
                if requiresNestedGroup { items.append(PronunciationHelper.clone(item, text: normalizeText(item.text))) }
                else { items += prepared.flatMap(\.leaves) }
            }
            return [.full(FullSyllableInfo(subItems: items, groupPronunciations: full.groupPronunciations))]
        }
        let text = normalizeText(source.text)
        var parts = !text.isEmpty && shouldSplitToken(text) ? splitIntoTokens(text, startTime: source.startTime, endTime: source.endTime)
            : [SyllableInfo(text: text, startTime: source.startTime, endTime: source.endTime)]
        if parts.count == 1 { parts[0].pronunciations = source.pronunciations; return parts.map(Syllable.syllable) }
        var shared = Pronunciations()
        for entry in source.pronunciations {
            let tokens = entry.values.count == parts.count ? entry.values : splitPronunciationAtWhitespace(entry.values.joined())
            if tokens.count == parts.count { for index in parts.indices { parts[index].pronunciations[entry.language] = [tokens[index]] } }
            else { shared[entry.language] = entry.values }
        }
        return shared.isEmpty ? parts.map(Syllable.syllable) : [.full(FullSyllableInfo(subItems: parts, groupPronunciations: shared))]
    }
    private static func splitPronunciationAtWhitespace(_ text: String) -> [String] {
        let units = Array(text.unicodeScalars)
        var tokens: [String] = [], start = 0, hasText = false, separator = false
        for index in units.indices {
            if CharacterSet.whitespacesAndNewlines.contains(units[index]) { separator = hasText }
            else {
                if separator { tokens.append(String(String.UnicodeScalarView(units[start..<index]))); start = index }
                hasText = true; separator = false
            }
        }
        if start < units.count { tokens.append(String(String.UnicodeScalarView(units[start...]))) }
        return tokens
    }
    private static func removeRedundantTranslations(_ line: inout Line, isBackground: Bool) {
        guard line.isFull, !line.translations.isEmpty else { return }
        let original = normalizeForCompare(line.text, isBackground: isBackground)
        line.translations = line.translations.filter { normalizeForCompare($0.value, isBackground: isBackground) != original }
    }
    private static func normalizeForCompare(_ text: String, isBackground: Bool) -> String {
        var result = collapseSpaces(normalizeText(text))
        if isBackground, (result.first == "(" && result.last == ")" || result.first == "（" && result.last == "）"), result.count >= 2 {
            result = String(result.dropFirst().dropLast())
        }
        return collapseSpaces(result)
    }
    private static func collapseSpaces(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }
    private static func trimBoundary(_ item: Syllable, start: Bool) -> Syllable {
        func trim(_ text: String) -> String {
            let scalars = text.unicodeScalars
            let result = start ? Array(scalars.drop(while: { CharacterSet.whitespacesAndNewlines.contains($0) }))
                : Array(scalars.reversed().drop(while: { CharacterSet.whitespacesAndNewlines.contains($0) }).reversed())
            return String(String.UnicodeScalarView(result))
        }
        switch item {
        case .syllable(var leaf): leaf.text = trim(leaf.text); return .syllable(leaf)
        case .full(var group):
            if !group.subItems.isEmpty { let index = start ? 0 : group.subItems.count - 1; group.subItems[index].text = trim(group.subItems[index].text) }
            return .full(group)
        }
    }
    private static func shouldSplitToken(_ text: String) -> Bool {
        var zhja = 0, hasLatin = false
        for scalar in text.unicodeScalars {
            if SyllableWordMerger.isChineseOrJapaneseCharacter(scalar) { zhja += 1 }
            else if isLatinWordChar(scalar) { hasLatin = true }
        }
        return zhja >= 2 || zhja >= 1 && hasLatin || hasLatin && (text.contains(" ") || text.contains("-"))
    }
    private static func splitIntoTokens(_ text: String, startTime: Int, endTime: Int) -> [SyllableInfo] {
        let tokens = tokenizeMixed(text)
        guard tokens.count > 1 else { return [SyllableInfo(text: text, startTime: startTime, endTime: endTime)] }
        let total = endTime - startTime
        guard total > 0 else { return tokens.map { SyllableInfo(text: $0, startTime: startTime, endTime: endTime) } }
        let weights = tokens.map(tokenWeight), weightSum = max(1, weights.reduce(0, +))
        var allocated = 0, current = startTime, result: [SyllableInfo] = []
        for index in tokens.indices {
            var duration: Int
            if index == tokens.count - 1 { duration = total - allocated }
            else {
                duration = max(1, Int((Double(total) * Double(weights[index]) / Double(weightSum)).rounded(.toNearestOrAwayFromZero)))
                let minimumRemaining = tokens.count - 1 - index
                if allocated + duration > total - minimumRemaining { duration = total - allocated - minimumRemaining }
            }
            result.append(SyllableInfo(text: tokens[index], startTime: current, endTime: current + duration))
            current += duration; allocated += duration
        }
        return result
    }
    private static func tokenizeMixed(_ text: String) -> [String] {
        var tokens: [String] = [], buffer = ""
        func flush() { if !buffer.isEmpty { tokens.append(buffer); buffer = "" } }
        for scalar in text.unicodeScalars {
            if scalar == "\r" || scalar == "\n" { continue }
            if SyllableWordMerger.isChineseOrJapaneseCharacter(scalar) { flush(); tokens.append(String(scalar)); continue }
            if scalar == " " || scalar == "-" {
                if !buffer.isEmpty { buffer.unicodeScalars.append(scalar); flush() }
                else if !tokens.isEmpty { tokens[tokens.count - 1].unicodeScalars.append(scalar) }
                else { buffer.unicodeScalars.append(scalar) }
                continue
            }
            if isLatinWordChar(scalar) || !buffer.isEmpty { buffer.unicodeScalars.append(scalar) }
            else if !tokens.isEmpty { tokens[tokens.count - 1].unicodeScalars.append(scalar) }
            else { buffer.unicodeScalars.append(scalar) }
        }
        flush(); return tokens.filter { !$0.isEmpty }
    }
    private static func tokenWeight(_ text: String) -> Int {
        if text.unicodeScalars.contains(where: SyllableWordMerger.isChineseOrJapaneseCharacter) { return 1 }
        return max(1, text.unicodeScalars.filter { $0.value <= 0xffff && CharacterSet.alphanumerics.contains($0) }.count)
    }
    private static func isLatinWordChar(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value <= 0xffff && CharacterSet.alphanumerics.contains(scalar) || scalar == "'" || scalar == "’"
    }
    private static func normalizeText(_ text: String) -> String { text.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "") }

    public static func capitalizationNormalization(_ list: inout [Line]) {
        guard !list.isEmpty else { return }
        let strings = list.flatMap { [$0.text] + ($0.subLine.map { [$0.text] } ?? []) }
        let kinds = strings.map(lineCaseKind)
        let lower = kinds.filter { $0 == 1 }.count, upper = kinds.filter { $0 == 2 }.count
        let lowerFirst: Bool
        if Double(upper) / Double(kinds.count) >= 0.9 { lowerFirst = true }
        else if Double(lower) / Double(kinds.count) >= 0.9 { lowerFirst = false }
        else { return }
        for index in list.indices {
            list[index] = applyingCapitalization(list[index], lowerFirst: lowerFirst)
            if let sub = list[index].subLine { list[index].subLine = applyingCapitalization(sub, lowerFirst: lowerFirst) }
        }
    }
    private static func lineCaseKind(_ text: String) -> Int {
        let scalars = text.unicodeScalars.filter { $0.value <= 0xffff && CharacterSet.letters.contains($0) }
        let upper = scalars.contains { CharacterSet.uppercaseLetters.contains($0) }, lower = scalars.contains { CharacterSet.lowercaseLetters.contains($0) }
        return upper && !lower ? 2 : lower && !upper ? 1 : 0
    }
    private static func applyingCapitalization(_ line: Line, lowerFirst: Bool) -> Line {
        guard !line.text.isEmpty else { return line }
        var result = line
        let normalized = normalizeSentenceCase(line.text, lowerFirst: lowerFirst) as NSString
        if !line.isSyllable || line.syllables.isEmpty { result.text = normalized as String; return result }
        var position = 0
        result.syllables = line.syllables.map { item in
            let length = item.text.utf16.count
            guard length > 0, position + length <= normalized.length else { return item }
            let text = normalized.substring(with: NSRange(location: position, length: length)); position += length
            return rewrite(item, text: text)
        }
        return result
    }
    private static func rewrite(_ item: Syllable, text: String) -> Syllable {
        switch item {
        case .syllable(var leaf): leaf.text = text; return .syllable(leaf)
        case .full(var group):
            guard !group.subItems.isEmpty else { return .syllable(SyllableInfo(text: text, startTime: group.startTime, endTime: group.endTime, pronunciations: group.pronunciations)) }
            var position = 0; let source = text as NSString
            for index in group.subItems.indices {
                let length = group.subItems[index].text.utf16.count
                guard length > 0, position + length <= source.length else { continue }
                group.subItems[index].text = source.substring(with: NSRange(location: position, length: length)); position += length
            }
            return .full(group)
        }
    }
    private static func normalizeSentenceCase(_ text: String, lowerFirst: Bool) -> String {
        func letter(_ unit: UInt16) -> Bool { Unicode.Scalar(unit).map { CharacterSet.letters.contains($0) } ?? false }
        func transform(_ unit: UInt16, uppercase: Bool) -> UInt16 {
            guard let scalar = Unicode.Scalar(unit) else { return unit }
            let result = Array((uppercase ? String(scalar).uppercased() : String(scalar).lowercased()).utf16)
            return result.count == 1 ? result[0] : unit
        }
        let source = Array(text.utf16).map { lowerFirst ? transform($0, uppercase: false) : $0 }
        var result = source, capNext = true
        for index in source.indices {
            let unit = source[index]
            if unit == 105 && (index == 0 || !letter(source[index - 1])) && (index + 1 == source.count || !letter(source[index + 1])) {
                result[index] = 73; capNext = false; continue
            }
            if letter(unit), capNext { result[index] = transform(unit, uppercase: true); capNext = false }
            if [46, 63, 33, 0x3002, 0xff1f, 0xff01].contains(unit) { capNext = true }
        }
        return String(decoding: result, as: UTF16.self)
    }
}

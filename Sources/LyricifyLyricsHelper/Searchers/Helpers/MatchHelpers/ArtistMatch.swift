import Foundation

public extension CompareHelper {
    static func compareArtist(_ lhs: [String]?, _ rhs: [String]?) -> ArtistMatchType? {
        guard let lhs, let rhs else { return nil }
        let first = lhs.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map { ChineseHelper.toSC($0.lowercased(), force: true) }
        let second = rhs.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map { ChineseHelper.toSC($0.lowercased(), force: true) }
        guard !first.isEmpty, !second.isEmpty else { return nil }
        let count = second.reduce(0) { total, artist in total + (first.contains(where: { $0.utf16.elementsEqual(artist.utf16) }) ? 1 : 0) }
        if count == first.count && first.count == second.count { return .perfect }
        if count + 1 >= first.count && first.count >= 2 || first.count > 6 && Double(count) / Double(first.count) > 0.8 { return .veryHigh }
        if count == 1 && first.count == 1 && second.count == 2 { return .high }
        // Keep the upstream case-sensitive "Various" check after lowercasing.
        if first.count > 5 && (second[0].contains("Various") || second[0].contains("群星")) { return .veryHigh }
        if first.count > 7 && second.count > 7 && Double(count) / Double(first.count) > 0.66 { return .high }
        if first.count == 1 && second.count > 1 && first[0].hasPrefix(second[0]) { return .high }
        if first.count == 1 && second.count > 1 && second[0].utf16.count > 3 && (first[0] as NSString).range(of: second[0], options: .literal).location != NSNotFound { return .high }
        if first.count == 1 && second.count > 1 && second[0].utf16.count > 1 && (first[0] as NSString).range(of: second[0], options: .literal).location != NSNotFound { return .medium }
        if count == 1 && first.count == 1 && second.count >= 3 { return .medium }
        if count >= 2 { return .low }
        return .noMatch
    }
}

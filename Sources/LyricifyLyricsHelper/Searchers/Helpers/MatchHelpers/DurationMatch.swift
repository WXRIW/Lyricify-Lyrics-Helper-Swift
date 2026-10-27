import Foundation

public extension CompareHelper {
    static func compareDuration(_ lhs: Int?, _ rhs: Int?) -> DurationMatchType? {
        guard let lhs, let rhs, lhs != 0, rhs != 0 else { return nil }
        // Model input is integer milliseconds. Avoid trapping on invalid Int extremes.
        let difference = lhs.subtractingReportingOverflow(rhs)
        guard !difference.overflow, difference.partialValue != Int.min else { return .noMatch }
        switch abs(difference.partialValue) {
        case 0: return .perfect
        case ..<300: return .veryHigh
        case ..<700: return .high
        case ..<1500: return .medium
        case ..<3500: return .low
        default: return .noMatch
        }
    }
}

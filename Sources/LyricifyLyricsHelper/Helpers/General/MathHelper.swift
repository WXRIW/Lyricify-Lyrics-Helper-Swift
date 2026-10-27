import Foundation

public enum MathHelper {
    public static func min<T: Comparable>(_ lhs: T?, _ rhs: T?) -> T? { [lhs, rhs].compactMap { $0 }.min() }
    public static func max<T: Comparable>(_ lhs: T?, _ rhs: T?) -> T? { [lhs, rhs].compactMap { $0 }.max() }
    public static func greaterThanZero<T: Comparable & AdditiveArithmetic>(_ value: T) -> T { Swift.max(.zero, value) }
    public static func greaterThan<T: Comparable>(_ value: T, min: T) -> T { Swift.max(min, value) }
    public static func isBetween<T: Comparable>(_ value: T, _ a: T, _ b: T, containEdge: Bool = true) -> Bool {
        let lower = Swift.min(a, b), upper = Swift.max(a, b)
        return containEdge ? value >= lower && value <= upper : value > lower && value < upper
    }
    public static func swap<T>(_ lhs: inout T, _ rhs: inout T) { Swift.swap(&lhs, &rhs) }
}

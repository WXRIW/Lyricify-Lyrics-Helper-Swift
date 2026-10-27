/// C# model timestamps are Int32 and their subtraction is unchecked. Swift-only
/// wider timestamps use native-width wrapping subtraction, so extreme inputs
/// stay deterministic and never trap while ordinary wider differences stay exact.
enum CanonicalTimeArithmetic {
    static func subtract(_ lhs: Int, _ rhs: Int) -> Int {
        if let left = Int32(exactly: lhs), let right = Int32(exactly: rhs) { return Int(left &- right) }
        return lhs &- rhs
    }
}

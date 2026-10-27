import Foundation
import CoreFoundation

/// Local compatibility decoding for Newtonsoft-backed lyric formats. Source
/// adapters and Web API response trees keep their separate strict/raw paths.
enum ParserJSON {
    static func parse(_ input: String) throws -> JSONValue {
        if ParseUtilities.trim(input).isEmpty { return .null }
        let object = try JSONSerialization.jsonObject(with: Data(input.utf8), options: [.fragmentsAllowed, .json5Allowed])
        func convert(_ value: Any) throws -> JSONValue {
            if value is NSNull { return .null }
            if let value = value as? String { return .string(value) }
            if let value = value as? NSNumber {
                if CFGetTypeID(value) == CFBooleanGetTypeID() { return .bool(value.boolValue) }
                let kind = String(cString: value.objCType)
                // Keep 200 and 200.0 distinct: Musixmatch only accepts an
                // integral status-code token, even when the values compare equal.
                if kind == "d" || kind == "f" {
                    guard value.doubleValue.isFinite else { throw LyricsDecodingError.invalidFormat("Non-finite JSON number") }
                    return .number(value.decimalValue)
                }
                if kind == "Q" { return .unsignedInteger(value.uint64Value) }
                return .integer(value.int64Value)
            }
            if let values = value as? [Any] { return .array(try values.map(convert)) }
            if let values = value as? [String: Any] { return .object(try values.mapValues(convert)) }
            throw LyricsDecodingError.invalidFormat("JSON value")
        }
        return try convert(object)
    }
    /// JsonConvert's typed model property matching is case-insensitive; JObject
    /// lookups are not, so callers for Musixmatch use the ordinary subscript.
    static func field(_ value: JSONValue, _ key: String) -> JSONValue {
        if value.contains(key) { return value[key] }
        return value.objectValue?.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.value ?? .null
    }
    static func string(_ value: JSONValue) throws -> String? {
        switch value {
        case .null: return nil
        case .bool(let value): return value ? "true" : "false"
        case .array, .object: throw LyricsDecodingError.invalidFormat("JSON scalar string")
        default: return value.stringValue
        }
    }
    static func integer(_ value: JSONValue, missing: Int? = nil) throws -> Int {
        if value.isNull, let missing { return missing }
        if case .number = value, let double = value.doubleValue, double.isFinite {
            let rounded = double.rounded(.toNearestOrEven)
            guard rounded >= Double(Int32.min), rounded <= Double(Int32.max) else { throw LyricsDecodingError.invalidFormat("32-bit JSON integer") }
            return Int(rounded)
        }
        guard let text = try string(value), let number = ParseUtilities.int32(text) else { throw LyricsDecodingError.invalidFormat("32-bit JSON integer") }
        return Int(number)
    }
    static func floating(_ value: JSONValue, missing: Double = 0) throws -> Double {
        if value.isNull { return missing }
        guard let text = try string(value), let number = Double(ParseUtilities.trim(text)), number.isFinite else { throw LyricsDecodingError.invalidFormat("JSON floating number") }
        return number
    }
}

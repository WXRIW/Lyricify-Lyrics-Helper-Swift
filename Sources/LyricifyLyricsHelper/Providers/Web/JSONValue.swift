import Foundation

/// A lossless field-preserving service response tree. Integral identifiers do not pass through Double.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case string(String)
    case integer(Int64)
    case unsignedInteger(UInt64)
    case number(Decimal)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode(Int64.self) { self = .integer(value) }
        else if let value = try? container.decode(UInt64.self) { self = .unsignedInteger(value) }
        else if let value = try? container.decode(Decimal.self) { self = .number(value) }
        else if let value = try? container.decode([JSONValue].self) { self = .array(value) }
        else { self = .object(try container.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .unsignedInteger(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    public subscript(_ key: String) -> JSONValue {
        get { objectValue?[key] ?? .null }
        set { var value = objectValue ?? [:]; value[key] = newValue; self = .object(value) }
    }
    public subscript(_ index: Int) -> JSONValue {
        guard case .array(let values) = self, values.indices.contains(index) else { return .null }
        return values[index]
    }
    public var stringValue: String? {
        switch self {
        case .string(let value): return value
        case .integer(let value): return String(value)
        case .unsignedInteger(let value): return String(value)
        case .number(let value): return NSDecimalNumber(decimal: value).stringValue
        default: return nil
        }
    }
    public var intValue: Int? { stringValue.flatMap(Int.init) }
    public var doubleValue: Double? { stringValue.flatMap(Double.init) }
    public var boolValue: Bool? { if case .bool(let value) = self { return value }; return nil }
    public var arrayValue: [JSONValue]? { if case .array(let value) = self { return value }; return nil }
    public var objectValue: [String: JSONValue]? { if case .object(let value) = self { return value }; return nil }
    public var isNull: Bool { self == .null }
    public func contains(_ key: String) -> Bool { objectValue?[key] != nil }
    public func value(at path: [String]) -> JSONValue { path.reduce(self) { $0[$1] } }
    public func decoded<T: Decodable>(as type: T.Type) throws -> T { try JSONDecoder().decode(type, from: encoded()) }
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
    public func jsonString() throws -> String { String(decoding: try encoded(), as: UTF8.self) }
    public static func parse(_ data: Data) throws -> JSONValue {
        do { return try JSONDecoder().decode(JSONValue.self, from: data) }
        catch { throw WebAPIError.invalidResponse("JSON") }
    }
    /// QQ's older endpoints return callback(JSON); this never executes JavaScript.
    public static func parseJSONP(_ data: Data) throws -> JSONValue {
        if let value = try? parse(data) { return value }
        guard let text = String(data: data, encoding: .utf8),
              let first = text.firstIndex(of: "("), let last = text.lastIndex(of: ")"), first < last,
              text[..<first].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." }) else {
            throw WebAPIError.invalidResponse("JSONP")
        }
        return try parse(Data(text[text.index(after: first)..<last].utf8))
    }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int64) { self = .integer(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, JSONValue)...) { self = .object(Dictionary(elements, uniquingKeysWith: { _, new in new })) }
    public init(nilLiteral: ()) { self = .null }
}

import Foundation

/// YRC credit-row wire model. Optional strings preserve absent source fields.
public struct CreditsInfo: Codable, Hashable, Sendable {
    public struct Credit: Codable, Hashable, Sendable {
        public var text: String?
        public var image: String?
        public var orpheus: String?
        public init(text: String? = nil, image: String? = nil, orpheus: String? = nil) {
            self.text = text; self.image = image; self.orpheus = orpheus
        }
        enum CodingKeys: String, CodingKey { case text = "tx", image = "li", orpheus = "or" }
        public init(from decoder: Decoder) throws {
            let value = try JSONValue(from: decoder)
            guard value.objectValue != nil else { throw LyricsDecodingError.invalidFormat("YRC credit") }
            text = try ParserJSON.string(ParserJSON.field(value, "tx"))
            image = try ParserJSON.string(ParserJSON.field(value, "li"))
            orpheus = try ParserJSON.string(ParserJSON.field(value, "or"))
        }
    }
    public var timestamp: Int
    public var credits: [Credit]?
    public init(timestamp: Int = 0, credits: [Credit]? = nil) { self.timestamp = timestamp; self.credits = credits }
    enum CodingKeys: String, CodingKey { case timestamp = "t", credits = "c" }
    public init(from decoder: Decoder) throws {
        let value = try JSONValue(from: decoder)
        guard value.objectValue != nil else { throw LyricsDecodingError.invalidFormat("YRC credits") }
        timestamp = try ParserJSON.integer(ParserJSON.field(value, "t"), missing: 0)
        let raw = ParserJSON.field(value, "c")
        if raw.isNull { credits = nil }
        else {
            guard let items = raw.arrayValue else { throw LyricsDecodingError.invalidFormat("YRC credit array") }
            credits = try items.map { try JSONDecoder().decode(Credit.self, from: $0.encoded()) }
        }
    }
}

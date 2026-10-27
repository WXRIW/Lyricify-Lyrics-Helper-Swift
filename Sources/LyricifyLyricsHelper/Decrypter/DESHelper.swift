// Swift implementation of the fixed Helper's modified QRC DES; see LICENSE and NOTICE.
import Foundation

/// QRC's protocol-specific DES variant. This is not standard DES or a general
/// encryption recommendation. Operations process exactly one unpadded 8-byte block.
public enum DESHelper {
    public enum Mode: UInt32, Codable, Sendable { case decrypt = 0, encrypt = 1 }
    public static let DECRYPT: UInt32 = Mode.decrypt.rawValue
    public static let ENCRYPT: UInt32 = Mode.encrypt.rawValue
    /// Six bytes per round, in execution order (sixteen rounds).
    public typealias Schedule = [[UInt8]]
    /// Three independent sixteen-round schedules, in execution order.
    public typealias TripleSchedule = [Schedule]

    public static func keySchedule(_ key: Data, mode: Mode) throws -> Schedule {
        guard key.count == 8 else { throw LyricsDecodingError.crypto("QRC DES key must contain exactly 8 bytes") }
        return QRCModifiedDES.keySchedule(Array(key), encrypt: mode == .encrypt)
    }
    public static func keySchedule(_ key: Data, mode: UInt32) throws -> Schedule {
        try keySchedule(key, mode: checkedMode(mode))
    }
    public static func crypt(_ input: Data, key: Schedule) throws -> Data {
        try validate(key)
        guard input.count == 8 else { throw LyricsDecodingError.crypto("QRC DES input must contain exactly 8 bytes") }
        return Data(QRCModifiedDES.crypt(Array(input), schedule: key))
    }
    public static func tripleDESKeySetup(_ key: Data, mode: Mode) throws -> TripleSchedule {
        guard key.count == 24 else { throw LyricsDecodingError.crypto("QRC triple DES key must contain exactly 24 bytes") }
        return QRCModifiedDES.tripleSchedule(Array(key), encrypt: mode == .encrypt)
    }
    public static func tripleDESKeySetup(_ key: Data, mode: UInt32) throws -> TripleSchedule {
        try tripleDESKeySetup(key, mode: checkedMode(mode))
    }
    public static func tripleDESCrypt(_ input: Data, key: TripleSchedule) throws -> Data {
        guard key.count == 3 else { throw LyricsDecodingError.crypto("QRC triple DES requires exactly 3 schedules") }
        for schedule in key { try validate(schedule) }
        guard input.count == 8 else { throw LyricsDecodingError.crypto("QRC DES input must contain exactly 8 bytes") }
        return Data(QRCModifiedDES.tripleCrypt(Array(input), schedule: key))
    }
    private static func checkedMode(_ value: UInt32) throws -> Mode {
        guard let mode = Mode(rawValue: value) else { throw LyricsDecodingError.crypto("QRC DES mode must be 0 or 1") }
        return mode
    }
    private static func validate(_ schedule: Schedule) throws {
        guard schedule.count == 16, schedule.allSatisfy({ $0.count == 6 }) else {
            throw LyricsDecodingError.crypto("QRC DES schedule must contain 16 rows of 6 bytes")
        }
    }
    /// Decrypts a QRC payload using a single key expansion for every block.
    static func decryptQRC(_ bytes: Data, key: Data) throws -> Data {
        guard !bytes.isEmpty, bytes.count.isMultiple(of: 8) else {
            throw LyricsDecodingError.crypto("invalid QRC payload")
        }
        let schedule = try tripleDESKeySetup(key, mode: .decrypt)
        return Data(QRCModifiedDES.decryptBlocks(Array(bytes), schedule: schedule))
    }
}

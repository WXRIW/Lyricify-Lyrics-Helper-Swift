import Foundation
import XCTest
@testable import LyricifyLyricsHelper

final class CryptoTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let root = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        return try Data(contentsOf: root.appendingPathComponent("Crypto/" + name))
    }
    func testCSharpEncryptedQRCAndKRCVectors() throws {
        let qrc = String(decoding: try fixture("SyntheticEncryptedQRC.txt"), as: UTF8.self)
        let krc = try fixture("SyntheticEncryptedKRC.krc")
        XCTAssertEqual(try QrcDecrypter.decryptLyrics(qrc), "[1000,2000]Interop(1000,2000)")
        XCTAssertEqual(try QrcDecrypter.decryptLyrics(LyricsCrypto.data(hex: qrc)), "[1000,2000]Interop(1000,2000)")
        XCTAssertEqual(try KrcDecrypter.decryptLyrics(krc), "[1000,2000]Interop(1000,2000)")
        XCTAssertEqual(try KrcDecrypter.decryptLyrics(krc.base64EncodedString()), "[1000,2000]Interop(1000,2000)")
    }
    func testStandardAESVectorAndInvalidKeyIVCannotReachC() throws {
        let plain = try LyricsCrypto.data(hex: "6bc1bee22e409f96e93d7e117393172a")
        let key = try LyricsCrypto.data(hex: "2b7e151628aed2a6abf7158809cf4f3c")
        let cipher = try LyricsCrypto.aes(plain, key: key)
        XCTAssertEqual(cipher.prefix(16), try LyricsCrypto.data(hex: "3ad77bb40d7a3660a89ecaf32466ef97"))
        XCTAssertEqual(try LyricsCrypto.aes(cipher, key: key, decrypt: true), plain)
        XCTAssertThrowsError(try LyricsCrypto.aes(plain, key: Data([1])))
        XCTAssertThrowsError(try LyricsCrypto.aes(plain, key: key, iv: Data([1]), ecb: false))
        XCTAssertEqual(LyricsCrypto.md5(Data("abc".utf8)), "900150983CD24FB0D6963F7D28E17F72")
    }
    func testKRCConsumesOnlyOneLeadingBOMAndPreservesAllOtherText() throws {
        struct Vector: Decodable { var base64: String; var expected: String }
        let vectors = try JSONDecoder().decode([Vector].self, from: fixture("KRCBOMCases.json"))
        for vector in vectors {
            XCTAssertEqual(try KrcDecrypter.decryptLyrics(vector.base64), vector.expected)
        }
    }
    func testQRCMatchesCSharpSingleLeadingBOMRemoval() throws {
        let encrypted = String(decoding: try fixture("SyntheticBOMEncryptedQRC.txt"), as: UTF8.self)
        XCTAssertEqual(try QrcDecrypter.decryptLyrics(encrypted), "\u{feff}North\u{feff}")
    }
    func testCompressedLimitsAndCorruptionFailClosed() throws {
        let compressed = try fixture("Expanded4096.zlib")
        XCTAssertEqual(try LyricsCrypto.inflate(compressed, maximumSize: 4096), Data(repeating: 97, count: 4096))
        XCTAssertThrowsError(try LyricsCrypto.inflate(compressed, maximumSize: 4095))
        XCTAssertThrowsError(try LyricsCrypto.inflate(compressed, maximumSize: -1))
        XCTAssertThrowsError(try LyricsCrypto.inflate(compressed.dropLast(3)))
        XCTAssertThrowsError(try LyricsCrypto.decodeQRC("abc"))
        XCTAssertThrowsError(try LyricsCrypto.decodeQRC("zzzzzzzzzzzzzzzz"))
        XCTAssertThrowsError(try LyricsCrypto.decodeKRC(Data("krc1".utf8)))
        XCTAssertThrowsError(try KrcDecrypter.decryptLyrics("invalid~base64"))
    }
}

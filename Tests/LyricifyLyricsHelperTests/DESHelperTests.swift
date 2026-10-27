import Foundation
import XCTest
import LyricifyLyricsHelper

final class DESHelperTests: XCTestCase {
    private struct Oracle: Decodable {
        struct Vector: Decodable {
            let name: String
            let triple: Bool
            let mode: UInt32
            let keyHex: String
            let inputHex: String
            let scheduleHex: String
            let outputHex: String
        }
        let schemaVersion: Int
        let upstreamCommit: String
        let sourceSHA256: String
        let vectors: [Vector]
    }

    func testOriginalCSharpSchedulesAndBlocksInBothModes() throws {
        let root = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let data = try Data(contentsOf: root.appendingPathComponent("Crypto/DES-oracle.json"))
        let oracle = try JSONDecoder().decode(Oracle.self, from: data)
        XCTAssertEqual(oracle.schemaVersion, 1)
        XCTAssertEqual(oracle.upstreamCommit, "3fc579b029c24a1f54ebb2fd002ee3624c85c7e7")
        XCTAssertEqual(oracle.sourceSHA256, "311e1f7b3fad20ad4fad7bfd52441176f7aa6a86fa11a4bffa97010824e0d0b2")
        XCTAssertEqual(oracle.vectors.count, 14)
        XCTAssertEqual(Set(oracle.vectors.map(\.mode)), [DESHelper.ENCRYPT, DESHelper.DECRYPT])
        for vector in oracle.vectors {
            let key = try LyricsCrypto.data(hex: vector.keyHex)
            let input = try LyricsCrypto.data(hex: vector.inputHex)
            let expectedSchedule = try LyricsCrypto.data(hex: vector.scheduleHex)
            let expectedOutput = try LyricsCrypto.data(hex: vector.outputHex)
            if vector.triple {
                let schedule = try DESHelper.tripleDESKeySetup(key, mode: vector.mode)
                XCTAssertEqual(Data(schedule.flatMap { $0.flatMap { $0 } }), expectedSchedule, vector.name)
                XCTAssertEqual(try DESHelper.tripleDESCrypt(input, key: schedule), expectedOutput, vector.name)
            } else {
                let schedule = try DESHelper.keySchedule(key, mode: vector.mode)
                XCTAssertEqual(Data(schedule.flatMap { $0 }), expectedSchedule, vector.name)
                XCTAssertEqual(try DESHelper.crypt(input, key: schedule), expectedOutput, vector.name)
            }
        }
    }

    func testInvalidShapesAreRejected() throws {
        for length in [0, 7, 9, 24] {
            XCTAssertThrowsError(try DESHelper.keySchedule(Data(repeating: 0, count: length), mode: .encrypt))
        }
        for length in [0, 8, 23, 25] {
            XCTAssertThrowsError(try DESHelper.tripleDESKeySetup(Data(repeating: 0, count: length), mode: .decrypt))
        }
        XCTAssertThrowsError(try DESHelper.keySchedule(Data(repeating: 0, count: 8), mode: UInt32(2)))
        XCTAssertThrowsError(try DESHelper.tripleDESKeySetup(Data(repeating: 0, count: 24), mode: UInt32.max))
        let single = try DESHelper.keySchedule(Data(repeating: 0, count: 8), mode: .encrypt)
        let triple = try DESHelper.tripleDESKeySetup(Data(repeating: 0, count: 24), mode: .decrypt)
        for length in [0, 7, 9, 16] {
            XCTAssertThrowsError(try DESHelper.crypt(Data(repeating: 0, count: length), key: single))
            XCTAssertThrowsError(try DESHelper.tripleDESCrypt(Data(repeating: 0, count: length), key: triple))
        }
        let block = Data(repeating: 0, count: 8)
        XCTAssertThrowsError(try DESHelper.crypt(block, key: []))
        XCTAssertThrowsError(try DESHelper.crypt(block, key: Array(single.dropLast())))
        var shortRow = single
        shortRow[7].removeLast()
        XCTAssertThrowsError(try DESHelper.crypt(block, key: shortRow))
        XCTAssertThrowsError(try DESHelper.tripleDESCrypt(block, key: Array(triple.dropLast())))
        XCTAssertThrowsError(try DESHelper.tripleDESCrypt(block, key: [single, shortRow, single]))
    }
}

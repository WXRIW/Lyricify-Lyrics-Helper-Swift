import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
import zlib
@testable import LyricifyLyricsHelper

final class QQMusicReferenceAPITests: XCTestCase {
    // C# QQMusic/Api.cs:454-482 skips individual decryption failures and only
    // permits plaintext LRC after a hexadecimal FormatException.
    func testBadMainDoesNotDiscardReadableTranslationAndAllBadTracksReturnNil() async throws {
        for main in ["", "broken", "0000000000000000"] {
            let raw = "<root><content>\(main)</content><contentts><![CDATA[[00:01]Translation]]></contentts></root>"
            let loaded = try await load(raw)
            let response = try XCTUnwrap(loaded)
            XCTAssertEqual(response.lyrics, "")
            XCTAssertEqual(response.translation, "[00:01]Translation")
            XCTAssertEqual(response.rawXML, raw)
        }
        for main in ["broken", "[1000,1000]Raw QRC(1000,1000)"] {
            let result = try await load("<root><content><![CDATA[\(main)]]></content><contentts>broken</contentts></root>")
            XCTAssertNil(result)
        }
    }
    // C# QQMusic/Api.cs:503-519 assigns only orig/ts and bases null on those
    // two fields. The existing Swift response metadata fields remain available.
    func testRomaMappingDoesNotCreateAStandardQQResponse() async throws {
        let result = try await load("<root><contentroma><![CDATA[[00:01]Reading]]></contentroma></root>")
        XCTAssertNil(result)
        let loaded = try await load("<root><content><![CDATA[[00:01]Main]]></content><contentroma><![CDATA[[00:01]Reading]]></contentroma></root>")
        XCTAssertEqual(loaded?.lyrics, "[00:01]Main")
        XCTAssertEqual(loaded?.pronunciation, "")
    }
    // C# QQMusic/Api.cs:485-500 only opens an XML-declared decrypted payload;
    // XmlUtils.Create failures propagate rather than becoming raw lyrics.
    func testDeclaredInnerXMLRepairsQuotesAndPropagatesMalformedXML() async throws {
        let valid = #"<?xml version="1.0"?><QrcInfos><Lyric_1 LyricContent="[1000,1000]Says "A"(1000,1000)" /></QrcInfos>"#
        let ciphertext = try encrypted(valid)
        let result = try await load("<root><content>\(ciphertext)</content></root>")
        XCTAssertEqual(result?.lyrics, "[1000,1000]Says \"A\"(1000,1000)")
        let malformed = #"<?xml version="1.0"?><QrcInfos><Lyric_1 LyricContent="[1000,1000]Broken(1000,1000)"/>"#
        let broken = try encrypted(malformed)
        do {
            _ = try await load("<root><content>\(broken)</content></root>")
            XCTFail("The reference propagates inner XML errors")
        } catch { XCTAssertTrue(error is LyricsDecodingError) }
    }
    func testUndeclaredDecryptedXMLStaysRawAsInTheReference() async throws {
        let raw = #"<QrcInfos><Lyric_1 LyricContent="[1000,1000]Raw(1000,1000)" /></QrcInfos>"#
        let ciphertext = try encrypted(raw)
        let result = try await load("<root><content>\(ciphertext)</content></root>")
        XCTAssertEqual(result?.lyrics, raw)
    }
    private func load(_ raw: String) async throws -> QQMusicLyricsResponse? {
        try await QQMusicAPI(transport: QQReferenceResponseTransport(raw: raw)).getLyrics(id: "synthetic-id")
    }
    /// Uses the existing upstream-derived modified-DES implementation only to
    /// wrap self-authored XML for API branch tests, not as a crypto oracle.
    private func encrypted(_ text: String) throws -> String {
        let source = Array(text.utf8)
        var length = compressBound(uLong(source.count))
        var compressed = [UInt8](repeating: 0, count: Int(length))
        let status = compressed.withUnsafeMutableBufferPointer { output in
            source.withUnsafeBufferPointer { input in
                compress2(output.baseAddress, &length, input.baseAddress, uLong(input.count), Z_BEST_COMPRESSION)
            }
        }
        guard status == Z_OK else { throw LyricsDecodingError.crypto("Synthetic compression") }
        var bytes = Array(compressed.prefix(Int(length)))
        bytes.append(contentsOf: repeatElement(0, count: (8 - bytes.count % 8) % 8))
        let schedule = try DESHelper.tripleDESKeySetup(LyricsProtocolConstants.qrcKey, mode: .encrypt)
        var encrypted = Data()
        for index in stride(from: 0, to: bytes.count, by: 8) {
            encrypted.append(try DESHelper.tripleDESCrypt(Data(bytes[index..<(index + 8)]), key: schedule))
        }
        return encrypted.map { String(format: "%02X", $0) }.joined()
    }
}

private struct QQReferenceResponseTransport: HTTPTransport {
    var raw: String
    func send(_ request: URLRequest) async throws -> HTTPResponse { HTTPResponse(data: Data(raw.utf8)) }
}

// Swift adaptation of Lyricify Lyrics Helper; see NOTICE.
import Foundation
import CommonCrypto
import zlib

public enum LyricsCrypto {
    public static func md5(_ data: Data) -> String {
        var digest = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
        data.withUnsafeBytes { _ = CC_MD5($0.baseAddress, CC_LONG(data.count), &digest) }
        return digest.map { String(format: "%02X", $0) }.joined()
    }
    public static func aes(_ data: Data, key: Data, iv: Data? = nil, decrypt: Bool = false, ecb: Bool = true) throws -> Data {
        try crypt(data, key: key, iv: iv, algorithm: CCAlgorithm(kCCAlgorithmAES), decrypt: decrypt, options: CCOptions(kCCOptionPKCS7Padding | (ecb ? kCCOptionECBMode : 0)))
    }
    public static func tripleDES(_ data: Data, key: Data, decrypt: Bool = true) throws -> Data {
        try crypt(data, key: key, iv: nil, algorithm: CCAlgorithm(kCCAlgorithm3DES), decrypt: decrypt, options: CCOptions(kCCOptionECBMode))
    }
    private static func crypt(_ data: Data, key: Data, iv: Data?, algorithm: CCAlgorithm, decrypt: Bool, options: CCOptions) throws -> Data {
        let blockSize = algorithm == CCAlgorithm(kCCAlgorithmAES) ? kCCBlockSizeAES128 : kCCBlockSize3DES
        let validKeys = algorithm == CCAlgorithm(kCCAlgorithmAES) ? [kCCKeySizeAES128, kCCKeySizeAES192, kCCKeySizeAES256] : [kCCKeySize3DES]
        guard validKeys.contains(key.count), iv == nil || iv?.count == blockSize else { throw LyricsDecodingError.crypto("invalid key or IV length") }
        guard data.count <= 8 * 1024 * 1024 else { throw LyricsDecodingError.tooLarge }
        var output = Data(count: data.count + 32)
        var written = 0
        let capacity = output.count
        let status: CCCryptorStatus = output.withUnsafeMutableBytes { out in
            data.withUnsafeBytes { input in key.withUnsafeBytes { keyBuffer in
                if let iv {
                    return iv.withUnsafeBytes { ivBuffer in
                        CCCrypt(CCOperation(decrypt ? kCCDecrypt : kCCEncrypt), algorithm, options, keyBuffer.baseAddress, key.count, ivBuffer.baseAddress, input.baseAddress, data.count, out.baseAddress, capacity, &written)
                    }
                }
                return CCCrypt(CCOperation(decrypt ? kCCDecrypt : kCCEncrypt), algorithm, options, keyBuffer.baseAddress, key.count, nil, input.baseAddress, data.count, out.baseAddress, capacity, &written)
            } }
        }
        guard status == kCCSuccess else { throw LyricsDecodingError.crypto("invalid encrypted payload (\(status))") }
        output.count = written
        return output
    }
    /// Bounded zlib/gzip decoding prevents malformed imports from allocating unlimited memory.
    public static func inflate(_ data: Data, maximumSize: Int = 8 * 1024 * 1024) throws -> Data {
        guard data.count <= 8 * 1024 * 1024, maximumSize >= 0 else { throw LyricsDecodingError.tooLarge }
        guard !data.isEmpty else { throw LyricsDecodingError.crypto("empty compressed payload") }
        var stream = z_stream()
        guard inflateInit2_(&stream, 15 + 32, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw LyricsDecodingError.crypto("decompressor initialization") }
        defer { inflateEnd(&stream) }
        return try data.withUnsafeBytes { buffer in
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: buffer.bindMemory(to: Bytef.self).baseAddress!)
            stream.avail_in = uInt(data.count)
            var result = Data()
            var chunk = [UInt8](repeating: 0, count: 32_768)
            while true {
                let status = chunk.withUnsafeMutableBytes { output -> Int32 in
                    stream.next_out = output.bindMemory(to: Bytef.self).baseAddress!
                    stream.avail_out = uInt(output.count)
                    return zlib.inflate(&stream, Z_NO_FLUSH)
                }
                let count = chunk.count - Int(stream.avail_out)
                guard result.count + count <= maximumSize else { throw LyricsDecodingError.tooLarge }
                result.append(contentsOf: chunk.prefix(count))
                if status == Z_STREAM_END { return result }
                guard status == Z_OK, count > 0 || stream.avail_in > 0 else { throw LyricsDecodingError.crypto("corrupt compressed payload") }
            }
        }
    }
    public static func decodeQRC(_ hexadecimal: String) throws -> String {
        guard hexadecimal.utf8.count <= 16 * 1024 * 1024 else { throw LyricsDecodingError.tooLarge }
        let bytes = try data(hex: hexadecimal)
        guard !bytes.isEmpty, bytes.count.isMultiple(of: 8) else { throw LyricsDecodingError.invalidFormat("QRC") }
        let decrypted = try DESHelper.decryptQRC(bytes, key: LyricsProtocolConstants.qrcKey)
        let plain = try inflate(decrypted)
        guard let text = String(data: plain, encoding: .utf8) else { throw LyricsDecodingError.invalidFormat("QRC UTF-8") }
        return removingLeadingBOM(text)
    }
    public static func decodeKRC(_ bytes: Data) throws -> String {
        guard bytes.count <= 8 * 1024 * 1024 else { throw LyricsDecodingError.tooLarge }
        guard bytes.count > 4 else { throw LyricsDecodingError.invalidFormat("KRC") }
        let key = LyricsProtocolConstants.krcKey
        let encrypted = bytes.dropFirst(4)
        let plain = try inflate(Data(encrypted.enumerated().map { $0.element ^ key[$0.offset % key.count] }))
        guard let text = String(data: plain, encoding: .utf8) else { throw LyricsDecodingError.invalidFormat("KRC UTF-8") }
        return removingLeadingBOM(text)
    }
    /// A BOM is a single leading marker. Additional or trailing U+FEFF is data.
    /// Unlike the C# KRC decrypter, a missing BOM never discards the first lyric.
    private static func removingLeadingBOM(_ text: String) -> String {
        text.hasPrefix("\u{feff}") ? String(text.dropFirst()) : text
    }
    public static func data(hex: String) throws -> Data {
        let bytes = Array(hex.filter { !$0.isWhitespace }.utf8)
        guard bytes.count.isMultiple(of: 2) else { throw LyricsDecodingError.invalidFormat("hexadecimal") }
        var result = Data(capacity: bytes.count / 2)
        for i in stride(from: 0, to: bytes.count, by: 2) {
            guard let value = UInt8(String(bytes: bytes[i..<i+2], encoding: .utf8) ?? "", radix: 16) else { throw LyricsDecodingError.invalidFormat("hexadecimal") }
            result.append(value)
        }
        return result
    }
}

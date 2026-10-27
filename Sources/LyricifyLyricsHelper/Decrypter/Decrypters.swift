import Foundation

/// Named equivalents of the upstream Decrypter/Qrc and Decrypter/Krc entries.
public enum QrcDecrypter {
    public static func decryptLyrics(_ hexadecimal: String) throws -> String { try LyricsCrypto.decodeQRC(hexadecimal) }
    public static func decryptLyrics(_ data: Data) throws -> String { try LyricsCrypto.decodeQRC(data.map { String(format: "%02x", $0) }.joined()) }
}
public enum KrcDecrypter {
    public static func decryptLyrics(_ data: Data) throws -> String { try LyricsCrypto.decodeKRC(data) }
    public static func decryptLyrics(_ base64: String) throws -> String {
        guard let data = Data(base64Encoded: base64) else { throw LyricsDecodingError.invalidFormat("KRC Base64") }
        return try decryptLyrics(data)
    }
}

public struct QrcHelper: Sendable {
    public let api: QQMusicAPI
    public init(api: QQMusicAPI = QQMusicAPI()) { self.api = api }
    public func getLyrics(id: String) async throws -> QQMusicLyricsResponse? { try await api.getLyrics(id: id) }
    public func getLyricsByMid(_ mid: String) async throws -> QQMusicLyricsResponse? {
        let song = try await api.getSong(id: mid)
        let identifier = song["data"][0]["id"]
        guard let id = identifier.stringValue ?? identifier.intValue.map(String.init) else { return nil }
        return try await getLyrics(id: id)
    }
}
public struct KrcHelper: Sendable {
    public let api: KugouAPI
    public init(api: KugouAPI = KugouAPI()) { self.api = api }
    public func getLyrics(id: String, accessKey: String) async throws -> String? { try await api.getLyrics(id: id, accessKey: accessKey) }
    public func getEncryptedLyrics(id: String, accessKey: String) async throws -> String? { try await api.getEncryptedLyrics(id: id, accessKey: accessKey) }
}

import Foundation

public actor SodaMusicAPI {
    private let client: WebClient
    private let now: @Sendable () -> Date
    private let deviceID: String
    private let installID: String
    public static let userAgent = "LunaPC/2.1.0(12292405)"
    public init(transport: any HTTPTransport = URLSessionTransport(), now: @escaping @Sendable () -> Date = { Date() }, deviceID: String? = nil, installID: String? = nil) {
        client = WebClient(transport: transport); self.now = now
        self.deviceID = deviceID ?? String(Int.random(in: 10_000_000...99_999_999)) + String(Int.random(in: 10_000_000...99_999_999))
        self.installID = installID ?? String(Int.random(in: 10_000_000...99_999_999)) + String(Int.random(in: 10_000_000...99_999_999))
    }
    public func search(keyword: String) async throws -> JSONValue {
        let query = ["device_platform": "android", "os": "android", "ssmix": "a", "cdid": "46556f98-1720-4248-83da-62b74b60b46a", "channel": "xiaomi_8478_64", "aid": "386088", "app_name": "luna", "version_code": "100198030", "version_name": "19.8.0", "manifest_version_code": "100198030", "update_version_code": "100198030", "resolution": "1080*1920", "dpi": "480", "device_type": "ABR-AL80", "device_brand": "HUAWEI", "language": "zh", "os_api": "35", "os_version": "15", "ac": "wifi", "device_model": "ABR-AL80", "tz_name": "Asia/Shanghai", "tz_offset": "28800", "package": "com.luna.music", "sim_region": "cn", "iid": installID, "device_id": deviceID, "_rticket": String(Int64(now().timeIntervalSince1970 * 1000)), "q": keyword, "cursor": "0", "count": "20"]
        return try await client.json(WebClient.request("https://api.qishui.com/luna/search/track", query: query, headers: ["Accept": "*/*", "User-Agent": "com.luna.music/100198030 (Linux; U; Android 15; zh_CN_#Hans; ABR-AL80; Build/V417IR;tt-ok/3.12.13.19)"]))
    }
    public func getDetail(id: String) async throws -> JSONValue {
        var value = try await client.json(WebClient.request("https://beta-luna.douyin.com/luna/h5/seo_track", query: ["track_id": id, "device_platform": "web"], headers: ["User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"]))
        if value["track"].isNull { value["track"] = value["seo_track"]["track"] }
        if value["track_player"].isNull { value["track_player"] = value["seo_track"]["track_player"] }
        return value
    }
}

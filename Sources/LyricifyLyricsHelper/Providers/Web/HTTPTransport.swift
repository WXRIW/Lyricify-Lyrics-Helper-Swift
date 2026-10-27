import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPResponse: Sendable, Equatable {
    public var data: Data
    public var statusCode: Int
    public var headers: [String: String]
    public init(data: Data, statusCode: Int = 200, headers: [String: String] = [:]) {
        self.data = data; self.statusCode = statusCode; self.headers = headers
    }
    public func header(_ name: String) -> String? { headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value }
}

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponse
}

/// URLSession configuration (including proxies) is supplied by the host, never changed globally.
public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession
    public init(session: URLSession) { self.session = session }
    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 20
        session = URLSession(configuration: configuration)
    }
    public init(configuration: URLSessionConfiguration) { session = URLSession(configuration: configuration) }
    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        do {
            let (data, response) = try await session.data(for: request)
            try Task.checkCancellation()
            guard let response = response as? HTTPURLResponse else { throw WebAPIError.invalidResponse("HTTP") }
            return HTTPResponse(data: data, statusCode: response.statusCode,
                headers: Dictionary(response.allHeaderFields.map { (String(describing: $0.key), String(describing: $0.value)) }, uniquingKeysWith: { _, value in value }))
        } catch let error as URLError where error.code == .cancelled { throw CancellationError() }
    }
}

public enum WebAPIError: Error, Equatable, Sendable {
    case invalidURL
    case invalidResponse(String)
    case configuration(String)
    case httpStatus(Int)
    case serviceStatus(Int, String?)
    case responseTooLarge
    case captcha
}

/// Reusable immutable transport configuration. Per-account state belongs to its API actor.
struct WebClient: Sendable {
    let transport: any HTTPTransport
    var maximumResponseBytes = 8 * 1024 * 1024
    static let userAgent = "Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/63.0.3239.132 Safari/537.36"
    static func request(_ endpoint: String, query: [String: String] = [:], method: String = "GET", body: Data? = nil, headers: [String: String] = [:], timeout: TimeInterval = 12) throws -> URLRequest {
        guard var components = URLComponents(string: endpoint), let scheme = components.scheme, ["https", "http"].contains(scheme) else { throw WebAPIError.invalidURL }
        let entries = query.keys.sorted().map { URLQueryItem(name: $0, value: query[$0]) }
        if !entries.isEmpty { components.queryItems = (components.queryItems ?? []) + entries }
        guard let url = components.url else { throw WebAPIError.invalidURL }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method; request.httpBody = body
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        return request
    }
    static func form(_ fields: [String: String]) -> Data {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return Data(fields.keys.sorted().map { key in
            "\(key.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")=\((fields[key] ?? "").addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&").utf8)
    }
    static func path(_ value: String) -> String { value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
    func response(_ request: URLRequest, validateStatus: Bool = true) async throws -> HTTPResponse {
        try Task.checkCancellation()
        let response: HTTPResponse
        do { response = try await transport.send(request) }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        try Task.checkCancellation()
        guard response.data.count <= maximumResponseBytes else { throw WebAPIError.responseTooLarge }
        if validateStatus && !(200..<300).contains(response.statusCode) { throw WebAPIError.httpStatus(response.statusCode) }
        return response
    }
    func json(_ request: URLRequest) async throws -> JSONValue { try JSONValue.parseJSONP(await response(request).data) }
    func string(_ request: URLRequest) async throws -> String {
        let data = try await response(request).data
        guard let text = String(data: data, encoding: .utf8) else { throw WebAPIError.invalidResponse("UTF-8") }
        return text
    }
}

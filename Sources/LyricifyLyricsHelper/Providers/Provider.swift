import Foundation

/// Swift protocol form of upstream's abstract provider contract. The original
/// QQ/Kugou/NetEase ProviderResult getters are unimplemented; use the concrete
/// web APIs and searchers rather than publishing throwing placeholder classes.
public protocol Provider: Sendable {
    var name: String { get }
    var displayName: String { get }
    func obtainLyrics() async throws -> any ProviderResult
}
public protocol ProviderResult: Sendable {
    var provider: any Provider { get }
    var searchResult: any SearchResult { get }
}
public typealias IProvider = Provider
public typealias IProviderResult = ProviderResult

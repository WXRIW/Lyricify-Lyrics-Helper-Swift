// Foundation XML support for the upstream XML helpers; see NOTICE.
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public final class LyricsXMLNode {
    public enum Content { case text(String), node(LyricsXMLNode) }
    public let name: String
    public let qualifiedName: String
    public let attributes: [String: String]
    public var content: [Content] = []
    public weak var parent: LyricsXMLNode?
    public init(name: String, attributes: [String: String]) { self.qualifiedName = name; self.name = name.components(separatedBy: ":").last ?? name; self.attributes = attributes }
    public var namespaceURI: String? {
        let parts = qualifiedName.components(separatedBy: ":")
        let declaration = parts.count > 1 ? "xmlns:\(parts[0])" : "xmlns"
        var node: LyricsXMLNode? = self
        while let value = node {
            if let namespace = value.attributes[declaration] { return namespace }
            node = value.parent
        }
        return nil
    }
    public var children: [LyricsXMLNode] { content.compactMap { if case .node(let node) = $0 { return node }; return nil } }
    public var descendants: [LyricsXMLNode] { [self] + children.flatMap(\.descendants) }
    public var text: String { content.map { switch $0 { case .text(let s): return s; case .node(let n): return n.text } }.joined() }
    public func attr(_ key: String) -> String? { attributes[key] ?? attributes.first { $0.key.components(separatedBy: ":").last == key }?.value }
}
public final class LyricsXMLTree: NSObject, XMLParserDelegate {
    var root: LyricsXMLNode?
    var current: LyricsXMLNode?
    var count = 0
    var depth = 0
    public static func parse(_ string: String) throws -> LyricsXMLNode {
        guard string.utf8.count <= 8 * 1024 * 1024 else { throw LyricsDecodingError.tooLarge }
        guard !string.localizedCaseInsensitiveContains("<!DOCTYPE"), !string.localizedCaseInsensitiveContains("<!ENTITY") else { throw LyricsDecodingError.invalidFormat("XML entities") }
        let delegate = LyricsXMLTree()
        let parser = XMLParser(data: Data(string.utf8)); parser.shouldResolveExternalEntities = false; parser.delegate = delegate
        guard parser.parse(), let root = delegate.root else { throw LyricsDecodingError.invalidFormat("XML") }; return root
    }
    public func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        count += 1; depth += 1
        guard count < 100_000, depth < 128 else { parser.abortParsing(); return }
        let node = LyricsXMLNode(name: qName ?? elementName, attributes: attributeDict)
        node.parent = current; current?.content.append(.node(node)); if root == nil { root = node }; current = node
    }
    public func parser(_ parser: XMLParser, foundCharacters string: String) {
        // XMLParser can split one text node at entities or arbitrary buffer
        // boundaries. Whitespace decisions must use the whole node.
        if let current, case .text(let previous)? = current.content.last {
            current.content[current.content.count - 1] = .text(previous + string)
        } else { current?.content.append(.text(string)) }
    }
    public func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { if let text = String(data: CDATABlock, encoding: .utf8) { current?.content.append(.text(text)) } }
    public func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) { current = current?.parent; depth -= 1 }
}

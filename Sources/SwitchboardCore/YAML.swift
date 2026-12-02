import Foundation

/// A parsed YAML value. Scalars are kept as strings; callers convert as needed.
public enum YAMLNode: Equatable {
    case null
    case scalar(String)
    case sequence([YAMLNode])
    case mapping([YAMLPair])

    public subscript(key: String) -> YAMLNode? {
        guard case .mapping(let pairs) = self else { return nil }
        return pairs.first { $0.key == key }?.value
    }
}

public struct YAMLPair: Equatable {
    public let key: String
    public let value: YAMLNode
}

public struct YAMLError: LocalizedError, Equatable, CustomStringConvertible {
    public let line: Int
    public let message: String
    public var description: String { "Line \(line): \(message)" }
    public var errorDescription: String? { description }
}

/// A small, dependency-free parser for the subset of YAML that config files use:
/// block mappings and sequences, plain/single/double-quoted scalars, `#` comments,
/// and single-line flow collections (`{ a: b }`, `[a, b]`).
/// Not supported (reported as errors): tabs for indentation, block scalars (`|`, `>`),
/// multi-line plain scalars, anchors and tags.
public enum YAML {
    public static func parse(_ text: String) throws -> YAMLNode {
        var parser = try Parser(text: text)
        return try parser.parseDocument()
    }
}

private struct Line {
    var indent: Int
    var text: String
    let number: Int
}

private struct Parser {
    var lines: [Line] = []
    var index = 0

    init(text: String) throws {
        let rawLines = text.split(separator: "\n", omittingEmptySubsequences: false)
        for (offset, raw) in rawLines.enumerated() {
            var line = String(raw)
            if line.hasSuffix("\r") { line.removeLast() }
            if offset == 0, line.hasPrefix("\u{FEFF}") { line.removeFirst() }
            let number = offset + 1
            let leading = line.prefix { $0 == " " || $0 == "\t" }
            let body = stripComment(String(line.dropFirst(leading.count)))
                .trimmingCharacters(in: .whitespaces)
            if body.isEmpty || body == "---" || body == "..." { continue }
            if leading.contains("\t") {
                throw YAMLError(line: number, message: "Use spaces, not tabs, for indentation")
            }
            lines.append(Line(indent: leading.count, text: body, number: number))
        }
    }

    mutating func parseDocument() throws -> YAMLNode {
        guard let first = lines.first else { return .null }
        let node = try parseBlock(indent: first.indent)
        if index < lines.count {
            throw YAMLError(line: lines[index].number, message: "Unexpected indentation")
        }
        return node
    }

    mutating func parseBlock(indent: Int) throws -> YAMLNode {
        let line = lines[index]
        if isSequenceItem(line.text) { return try parseSequence(indent: indent) }
        if try splitKey(line.text, line: line.number) != nil { return try parseMapping(indent: indent) }
        index += 1
        return try parseInline(line.text, line: line.number)
    }

    mutating func parseSequence(indent: Int) throws -> YAMLNode {
        var items: [YAMLNode] = []
        while index < lines.count, lines[index].indent == indent, isSequenceItem(lines[index].text) {
            let line = lines[index]
            let afterDash = line.text.dropFirst()
            let spaces = afterDash.prefix { $0 == " " }.count
            let rest = String(afterDash.dropFirst(spaces))
            if rest.isEmpty {
                index += 1
                if index < lines.count, lines[index].indent > indent {
                    items.append(try parseBlock(indent: lines[index].indent))
                } else {
                    items.append(.null)
                }
            } else {
                // Treat "- key: value" as a mapping that starts at the column after the dash.
                let column = indent + 1 + spaces
                lines[index] = Line(indent: column, text: rest, number: line.number)
                items.append(try parseBlock(indent: column))
            }
            try checkNoDeeperIndent(than: indent)
        }
        return .sequence(items)
    }

    mutating func parseMapping(indent: Int) throws -> YAMLNode {
        var pairs: [YAMLPair] = []
        while index < lines.count, lines[index].indent == indent {
            let line = lines[index]
            if isSequenceItem(line.text) {
                throw YAMLError(line: line.number, message: "Unexpected list item")
            }
            guard let (key, rest) = try splitKey(line.text, line: line.number) else {
                throw YAMLError(line: line.number, message: "Expected \"key: value\"")
            }
            if pairs.contains(where: { $0.key == key }) {
                throw YAMLError(line: line.number, message: "Duplicate key \"\(key)\"")
            }
            index += 1
            let value: YAMLNode
            if !rest.isEmpty {
                value = try parseInline(rest, line: line.number)
            } else if index < lines.count, lines[index].indent > indent {
                value = try parseBlock(indent: lines[index].indent)
            } else if index < lines.count, lines[index].indent == indent, isSequenceItem(lines[index].text) {
                value = try parseSequence(indent: indent)
            } else {
                value = .null
            }
            pairs.append(YAMLPair(key: key, value: value))
            try checkNoDeeperIndent(than: indent)
        }
        return .mapping(pairs)
    }

    func checkNoDeeperIndent(than indent: Int) throws {
        if index < lines.count, lines[index].indent > indent {
            throw YAMLError(line: lines[index].number, message: "Unexpected indentation")
        }
    }

    func isSequenceItem(_ text: String) -> Bool {
        text == "-" || text.hasPrefix("- ")
    }

    /// Splits `key: rest` (rest may be empty). Returns nil when the text is not a mapping entry.
    func splitKey(_ text: String, line: Int) throws -> (String, String)? {
        let chars = Array(text)
        guard let first = chars.first, !"{[".contains(first), !isSequenceItem(text) else { return nil }
        if first == "\"" || first == "'" {
            var scanner = Scanner(chars: chars, line: line)
            let key = try scanner.quoted()
            guard scanner.peek == ":", scanner.pos + 1 == chars.count || chars[scanner.pos + 1] == " " else {
                return nil
            }
            return (key, String(chars[(scanner.pos + 1)...]).trimmingCharacters(in: .whitespaces))
        }
        for i in chars.indices where chars[i] == ":" && (i + 1 == chars.count || chars[i + 1] == " ") {
            let key = String(chars[..<i]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { return nil }
            return (key, String(chars[(i + 1)...]).trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    func parseInline(_ text: String, line: Int) throws -> YAMLNode {
        guard let first = text.first else { return .null }
        switch first {
        case "|", ">":
            throw YAMLError(line: line, message: "Block scalars (| or >) are not supported; use a quoted string")
        case "&", "*", "!":
            throw YAMLError(line: line, message: "Anchors, aliases and tags are not supported; quote the value")
        case "{", "[", "\"", "'":
            var scanner = Scanner(chars: Array(text), line: line)
            let node = try scanner.flowValue()
            scanner.skipSpaces()
            guard scanner.atEnd else {
                throw YAMLError(line: line, message: "Unexpected text after value")
            }
            return node
        default:
            return plainScalar(text)
        }
    }
}

private func plainScalar(_ text: String) -> YAMLNode {
    text == "~" || text == "null" || text == "Null" || text == "NULL" ? .null : .scalar(text)
}

/// Removes a trailing `# comment` that is outside quotes and preceded by whitespace (or at the start).
private func stripComment(_ text: String) -> String {
    var quote: Character?
    var escaped = false
    var previous: Character = " "
    for (offset, char) in text.enumerated() {
        if let q = quote {
            if escaped { escaped = false }
            else if q == "\"" && char == "\\" { escaped = true }
            else if char == q { quote = nil }
        } else if char == "\"" || char == "'" {
            quote = char
        } else if char == "#" && (previous == " " || previous == "\t") {
            return String(text.prefix(offset))
        }
        previous = char
    }
    return text
}

/// Character scanner for quoted scalars and single-line flow collections.
private struct Scanner {
    let chars: [Character]
    let line: Int
    var pos = 0

    init(chars: [Character], line: Int) {
        self.chars = chars
        self.line = line
    }

    var atEnd: Bool { pos >= chars.count }
    var peek: Character? { atEnd ? nil : chars[pos] }

    mutating func skipSpaces() {
        while let c = peek, c == " " || c == "\t" { pos += 1 }
    }

    func error(_ message: String) -> YAMLError { YAMLError(line: line, message: message) }

    mutating func flowValue() throws -> YAMLNode {
        skipSpaces()
        switch peek {
        case "{": return try flowMapping()
        case "[": return try flowSequence()
        case "\"", "'": return .scalar(try quoted())
        default: return plainScalar(plain(stoppingAt: ",]}"))
        }
    }

    mutating func flowMapping() throws -> YAMLNode {
        pos += 1
        var pairs: [YAMLPair] = []
        skipSpaces()
        if peek == "}" { pos += 1; return .mapping([]) }
        while true {
            skipSpaces()
            let key: String
            if peek == "\"" || peek == "'" { key = try quoted() } else { key = plain(stoppingAt: ":,}") }
            skipSpaces()
            guard peek == ":", !key.isEmpty else { throw error("Expected \"key: value\" inside { }") }
            pos += 1
            if pairs.contains(where: { $0.key == key }) { throw error("Duplicate key \"\(key)\"") }
            skipSpaces()
            let value: YAMLNode = (peek == "," || peek == "}") ? .null : try flowValue()
            pairs.append(YAMLPair(key: key, value: value))
            skipSpaces()
            switch peek {
            case ",": pos += 1
            case "}": pos += 1; return .mapping(pairs)
            default: throw error("Expected , or } in mapping")
            }
        }
    }

    mutating func flowSequence() throws -> YAMLNode {
        pos += 1
        var items: [YAMLNode] = []
        skipSpaces()
        if peek == "]" { pos += 1; return .sequence([]) }
        while true {
            items.append(try flowValue())
            skipSpaces()
            switch peek {
            case ",": pos += 1
            case "]": pos += 1; return .sequence(items)
            default: throw error("Expected , or ] in list")
            }
        }
    }

    mutating func plain(stoppingAt stops: String) -> String {
        let start = pos
        while let c = peek, !stops.contains(c) { pos += 1 }
        return String(chars[start..<pos]).trimmingCharacters(in: .whitespaces)
    }

    mutating func quoted() throws -> String {
        let quote = chars[pos]
        pos += 1
        var result = ""
        while let c = peek {
            pos += 1
            if quote == "'" {
                if c == "'" {
                    if peek == "'" { result.append("'"); pos += 1; continue }
                    return result
                }
                result.append(c)
                continue
            }
            if c == "\"" { return result }
            guard c == "\\" else { result.append(c); continue }
            guard let e = peek else { break }
            pos += 1
            switch e {
            case "n": result.append("\n")
            case "t": result.append("\t")
            case "r": result.append("\r")
            case "0": result.append("\0")
            case "\"", "\\", "/", " ": result.append(e)
            case "u":
                let hex = String(chars[pos..<min(pos + 4, chars.count)])
                guard hex.count == 4, let code = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(code) else {
                    throw error("Invalid \\u escape")
                }
                result.unicodeScalars.append(scalar)
                pos += 4
            default: throw error("Unknown escape \\\(e)")
            }
        }
        throw error("Missing closing \(quote)")
    }
}

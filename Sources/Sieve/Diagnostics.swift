extension Sieve {
    /// A position in the original script.
    public struct SourceLocation: Equatable, Hashable, Sendable, Codable {
        public let utf8Offset: Int
        public let line: Int
        public let column: Int

        public init(utf8Offset: Int, line: Int, column: Int) {
            self.utf8Offset = utf8Offset
            self.line = line
            self.column = column
        }
    }

    /// A compile-time diagnostic.
    public struct CompileError: Error, Equatable, Sendable, CustomStringConvertible {
        public enum Category: String, Equatable, Hashable, Sendable, Codable {
            case lexical
            case syntax
            case semantic
            case capability
            case limit
        }

        public let category: Category
        public let message: String
        public let location: SourceLocation

        public init(category: Category, message: String, location: SourceLocation) {
            self.category = category
            self.message = message
            self.location = location
        }

        public var description: String {
            "\(category.rawValue) error at \(location.line):\(location.column): \(message)"
        }
    }

    /// A run-time evaluation diagnostic.
    public struct ExecutionError: Error, Equatable, Sendable, CustomStringConvertible {
        public enum Category: String, Equatable, Hashable, Sendable, Codable {
            case limit
            case semantic
        }

        public let category: Category
        public let message: String
        public let location: SourceLocation

        public init(category: Category, message: String, location: SourceLocation) {
            self.category = category
            self.message = message
            self.location = location
        }

        public var description: String {
            "\(category.rawValue) error at \(location.line):\(location.column): \(message)"
        }
    }
}

internal func sourceLocation(at offset: Int, in bytes: Span<UInt8>) -> Sieve.SourceLocation {
    var line = 1
    var column = 1
    var index = 0
    let end = min(max(offset, 0), bytes.count)

    while index < end {
        if bytes[index] == 0x0D, index + 1 < end, bytes[index + 1] == 0x0A {
            line += 1
            column = 1
            index += 2
        } else {
            column += 1
            index += 1
        }
    }
    return .init(utf8Offset: end, line: line, column: column)
}

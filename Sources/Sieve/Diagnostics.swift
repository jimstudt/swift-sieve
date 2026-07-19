extension Sieve {
    /// A position in the original script.
    public struct SourceLocation: Equatable, Hashable, Sendable, Codable {
        /// The zero-based byte offset in the script's UTF-8 representation.
        public let utf8Offset: Int

        /// The one-based source line.
        public let line: Int

        /// The one-based byte column within ``line``.
        public let column: Int

        /// Creates a source position.
        ///
        /// - Parameters:
        ///   - utf8Offset: The zero-based UTF-8 byte offset.
        ///   - line: The one-based source line.
        ///   - column: The one-based byte column within the line.
        public init(utf8Offset: Int, line: Int, column: Int) {
            self.utf8Offset = utf8Offset
            self.line = line
            self.column = column
        }
    }

    /// A compile-time diagnostic.
    public struct CompileError: Error, Equatable, Sendable, CustomStringConvertible {
        /// The compiler stage or constraint that diagnosed an error.
        public enum Category: String, Equatable, Hashable, Sendable, Codable {
            /// An invalid byte, token, string, comment, or line ending.
            case lexical

            /// A token sequence that does not conform to the grammar.
            case syntax

            /// A grammatically valid construct with invalid Sieve semantics.
            case semantic

            /// An unavailable, undeclared, or unsupported capability.
            case capability

            /// An implementation nesting or resource limit was exceeded.
            case limit
        }

        /// The category of compile-time failure.
        public let category: Category

        /// A human-readable explanation of the failure.
        public let message: String

        /// The source position associated with the failure.
        public let location: SourceLocation

        /// Creates a compile-time diagnostic.
        ///
        /// - Parameters:
        ///   - category: The category of failure.
        ///   - message: A human-readable explanation.
        ///   - location: The associated position in the original script.
        public init(category: Category, message: String, location: SourceLocation) {
            self.category = category
            self.message = message
            self.location = location
        }

        /// A concise description containing the category, line, column, and
        /// diagnostic message.
        public var description: String {
            "\(category.rawValue) error at \(location.line):\(location.column): \(message)"
        }
    }

    /// A run-time evaluation diagnostic.
    public struct ExecutionError: Error, Equatable, Sendable, CustomStringConvertible {
        /// The execution constraint that diagnosed an error.
        public enum Category: String, Equatable, Hashable, Sendable, Codable {
            /// A configured action or redirect limit was exceeded.
            case limit

            /// A runtime Sieve semantic constraint was violated.
            case semantic
        }

        /// The category of execution failure.
        public let category: Category

        /// A human-readable explanation of the failure.
        public let message: String

        /// The source position associated with the failing construct.
        public let location: SourceLocation

        /// Creates an execution diagnostic.
        ///
        /// - Parameters:
        ///   - category: The category of failure.
        ///   - message: A human-readable explanation.
        ///   - location: The associated position in the original script.
        public init(category: Category, message: String, location: SourceLocation) {
            self.category = category
            self.message = message
            self.location = location
        }

        /// A concise description containing the category, line, column, and
        /// diagnostic message.
        public var description: String {
            "\(category.rawValue) error at \(location.line):\(location.column): \(message)"
        }
    }
}

internal func sourceLocation(
    at offset: Int,
    in bytes: Span<UInt8>,
    newlineMode: Sieve.NewlineMode = .strict
) -> Sieve.SourceLocation {
    var line = 1
    var column = 1
    var index = 0
    let end = min(max(offset, 0), bytes.count)

    while index < end {
        if bytes[index] == 0x0D, index + 1 < end, bytes[index + 1] == 0x0A {
            line += 1
            column = 1
            index += 2
        } else if newlineMode == .tolerateBareNewlines, bytes[index] == 0x0A {
            line += 1
            column = 1
            index += 1
        } else if newlineMode == .tolerateBareNewlines,
                  index + 2 < end,
                  isUnicodeLineSeparator(at: index, bytes: bytes) {
            line += 1
            column = 1
            index += 3
        } else {
            column += 1
            index += 1
        }
    }
    return .init(utf8Offset: end, line: line, column: column)
}

/// The namespace for compiling and executing Sieve scripts.
public enum Sieve: Sendable {
    /// Compiles a Sieve script into an immutable program.
    public static func compile(_ source: String) throws(CompileError) -> Program {
        let utf8 = source.utf8Span
        let bytes = utf8.span
        var lexer = Lexer(returnComments: false)
        let lexemes = try lexer.lex(bytes: bytes)
        var parser = Parser(source: source, lexemes: lexemes)
        return Program(commands: try parser.parseProgram())
    }
}

extension Sieve {
    /// An opaque, immutable compiled Sieve program.
    public struct Program: Sendable {
        internal let commands: [Command]

        internal init(commands: [Command]) {
            self.commands = commands
        }

        /// Evaluates this program and returns an atomic action plan.
        ///
        /// If execution throws, no partial plan is returned. RFC 5228 requires
        /// the caller to perform an implicit keep in that situation.
        public func execute<M: Message>(
            message: M,
            limits: ExecutionLimits = .default
        ) throws(ExecutionError) -> [Action] {
            var executor = Executor(message: message, limits: limits)
            return try executor.execute(commands)
        }
    }

    /// An action requested by a Sieve program.
    public enum Action: Equatable, Hashable, Sendable {
        case keep
        case fileInto(mailbox: String)
        case redirect(address: String)
        case discard
    }

    /// Site-policy limits applied while constructing an action plan.
    public struct ExecutionLimits: Equatable, Hashable, Sendable {
        public static let `default` = ExecutionLimits(
            maximumActions: 100,
            maximumRedirects: 10
        )

        public let maximumActions: UInt
        public let maximumRedirects: UInt

        public init(maximumActions: UInt, maximumRedirects: UInt) {
            self.maximumActions = maximumActions
            self.maximumRedirects = maximumRedirects
        }
    }
}

extension Sieve {
    /// The semantic message data required by RFC 5228.
    ///
    /// Implementations perform ASCII-case-insensitive header lookup and
    /// return unfolded, charset-decoded header values. Address results omit
    /// phrases, comments, groups, and source routes.
    public protocol Message {
        /// The number of octets in the Internet Message representation.
        var size: UInt64 { get }

        /// All values for a header, or an empty array if it is absent.
        func headerValues(for name: String) -> [String]

        /// Parsed addresses, `[]` for a known address header with no usable
        /// addresses, or `nil` if the field is not address-bearing.
        func addresses(inHeaderNamed name: String) -> [Address]?

        /// A semantic envelope address, or `nil` when the part is unavailable.
        func envelopeAddress(for part: String) -> EnvelopeAddress?
    }

    /// A parsed email address used by address and envelope tests.
    public struct Address: Equatable, Hashable, Sendable, Codable {
        public let value: String
        public let localPart: String
        public let domain: String

        public init(value: String, localPart: String, domain: String) {
            self.value = value
            self.localPart = localPart
            self.domain = domain
        }
    }

    /// An SMTP-like envelope address.
    public enum EnvelopeAddress: Equatable, Hashable, Sendable {
        case address(Address)
        case nullReversePath
    }
}

extension Sieve.Message {
    public func addresses(inHeaderNamed name: String) -> [Sieve.Address]? { nil }
    public func envelopeAddress(for part: String) -> Sieve.EnvelopeAddress? { nil }
}

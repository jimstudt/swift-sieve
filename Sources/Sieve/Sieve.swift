/// The namespace for compiling and executing Sieve scripts.
public enum Sieve: Sendable {
    /// Compiles a Sieve script into an immutable program.
    ///
    /// Compilation validates the script's lexical structure, grammar,
    /// commands, arguments, capabilities, and implementation limits. It also
    /// validates code that execution might not reach.
    ///
    /// - Parameter source: The complete UTF-8 Sieve script to compile.
    /// - Returns: An opaque program that can be evaluated repeatedly.
    /// - Throws: A ``CompileError`` describing the first invalid construct.
    public static func compile(_ source: String) throws(CompileError) -> Program {
        try compile(source, newlineMode: .strict)
    }

    /// Compiles a Sieve script using the selected newline policy.
    ///
    /// In ``NewlineMode/tolerateBareNewlines`` mode, LF and U+2028 LINE
    /// SEPARATOR are accepted wherever RFC 5228 requires CRLF. Line endings
    /// inside string values are normalized to CRLF.
    ///
    /// - Parameters:
    ///   - source: The complete UTF-8 Sieve script to compile.
    ///   - newlineMode: The policy used to recognize source line endings.
    /// - Returns: An opaque program that can be evaluated repeatedly.
    /// - Throws: A ``CompileError`` describing the first invalid construct.
    public static func compile(
        _ source: String,
        newlineMode: NewlineMode
    ) throws(CompileError) -> Program {
        let utf8 = source.utf8Span
        let bytes = utf8.span
        var lexer = Lexer(returnComments: false, newlineMode: newlineMode)
        let lexemes = try lexer.lex(bytes: bytes)
        var parser = Parser(source: source, lexemes: lexemes, newlineMode: newlineMode)
        return Program(commands: try parser.parseProgram())
    }
}

extension Sieve {
    /// The policy used to recognize source line endings during compilation.
    public enum NewlineMode: Equatable, Hashable, Sendable {
        /// Accept only the CRLF line endings required by RFC 5228.
        case strict

        /// Also accept bare LF and U+2028 LINE SEPARATOR as line endings.
        ///
        /// Accepted non-CRLF line endings inside strings are normalized to
        /// CRLF in the compiled representation. A bare CR remains invalid.
        case tolerateBareNewlines
    }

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
        ///
        /// - Parameters:
        ///   - message: The semantic message data examined by the program.
        ///   - environment: Optional RFC 5183 execution-context information.
        ///   - limits: Site-policy limits for the generated action plan.
        /// - Returns: Actions in script order, including an implicit
        ///   ``Action/keep`` when no executed action cancels it.
        /// - Throws: An ``ExecutionError`` if an execution limit or runtime
        ///   semantic constraint is violated.
        public func execute<M: Message>(
            message: M,
            environment: (any Environment)? = nil,
            limits: ExecutionLimits = .default
        ) throws(ExecutionError) -> [Action] {
            var executor = Executor(message: message, environment: environment, limits: limits)
            return try executor.execute(commands)
        }
    }

    /// An action requested by a Sieve program.
    public enum Action: Equatable, Hashable, Sendable {
        /// Deliver the message to the user's default mailbox.
        case keep

        /// Deliver the message to a named mailbox.
        ///
        /// - Parameter mailbox: The UTF-8 mailbox name from the script.
        case fileInto(mailbox: String)

        /// Redirect the unchanged message to another address.
        ///
        /// - Parameter address: The validated Sieve address from the script.
        case redirect(address: String)

        /// Silently cancel delivery to the default mailbox.
        case discard

        /// Refuse delivery while preserving the exact UTF-8 refusal reason.
        ///
        /// The action consumer performs refusal according to RFC 5429,
        /// normally by generating an MDN unless protocol-level rejection can
        /// preserve the reason exactly.
        ///
        /// - Parameter reason: The reason supplied by the Sieve script.
        case reject(reason: String)

        /// Refuse delivery, favoring SMTP or LMTP protocol-level rejection.
        ///
        /// If protocol-level refusal fails, the action consumer follows RFC
        /// 5429's fallback behavior. It may replace a non-ASCII reason when
        /// the transport cannot convey UTF-8 response text.
        ///
        /// - Parameter reason: The reason supplied by the Sieve script.
        case ereject(reason: String)
    }

    /// Site-policy limits applied while constructing an action plan.
    public struct ExecutionLimits: Equatable, Hashable, Sendable {
        /// The standard policy of 100 total actions and 10 redirects.
        public static let `default` = ExecutionLimits(
            maximumActions: 100,
            maximumRedirects: 10
        )

        /// The maximum number of actions in the returned plan.
        public let maximumActions: UInt

        /// The maximum number of redirect actions in the returned plan.
        public let maximumRedirects: UInt

        /// Creates site-policy limits for program execution.
        ///
        /// A value of zero rejects the corresponding action category.
        ///
        /// - Parameters:
        ///   - maximumActions: The maximum total number of returned actions.
        ///   - maximumRedirects: The maximum number of returned redirects.
        public init(maximumActions: UInt, maximumRedirects: UInt) {
            self.maximumActions = maximumActions
            self.maximumRedirects = maximumRedirects
        }
    }
}

extension Sieve {
    /// Execution-context information exposed by RFC 5183's environment test.
    ///
    /// Every standard item defaults to unavailable. Return an empty string
    /// when an item exists but its value is empty; return `nil` when the item
    /// does not exist in the current execution context.
    public protocol Environment {
        /// The primary DNS domain associated with the execution context.
        var domain: String? { get }

        /// The fully qualified domain name of the executing host.
        var host: String? { get }

        /// The kind of service evaluating the script.
        var location: EnvironmentLocation? { get }

        /// The product name of the Sieve interpreter.
        var name: String? { get }

        /// The point relative to final delivery at which evaluation occurs.
        var phase: EnvironmentPhase? { get }

        /// The remote SMTP, LMTP, or Submission client's host name.
        ///
        /// Return `""` when the item exists but the host name could not be
        /// obtained, and `nil` when it is not applicable.
        var remoteHost: String? { get }

        /// The remote SMTP, LMTP, or Submission client's address literal.
        var remoteIP: String? { get }

        /// The product-specific version of the Sieve interpreter.
        var version: String? { get }

        /// Returns a vendor-defined environment item.
        ///
        /// This method is called only for item names beginning with `vnd.`.
        /// Return `nil` when the named item does not exist.
        ///
        /// - Parameter name: The complete vendor item name, including `vnd.`.
        /// - Returns: Its string value, an empty string, or `nil` if absent.
        func vendorExtension(_ name: String) -> String?
    }

    /// The kind of service evaluating a Sieve script.
    public enum EnvironmentLocation: String, Equatable, Hashable, Sendable, Codable {
        /// A Message Transfer Agent (`"MTA"`).
        case messageTransferAgent = "MTA"

        /// A Mail Delivery Agent (`"MDA"`).
        case mailDeliveryAgent = "MDA"

        /// A Mail User Agent (`"MUA"`).
        case mailUserAgent = "MUA"

        /// A Message Store (`"MS"`).
        case messageStore = "MS"
    }

    /// The point relative to final delivery where Sieve evaluation occurs.
    public enum EnvironmentPhase: String, Equatable, Hashable, Sendable, Codable {
        /// Processing before final delivery (`"pre"`).
        case pre = "pre"

        /// Processing during final delivery (`"during"`).
        case during = "during"

        /// Processing after final delivery (`"post"`).
        case post = "post"
    }

    /// The semantic message data required by the supported Sieve capabilities.
    ///
    /// Implementations perform ASCII-case-insensitive header lookup and
    /// return unfolded, charset-decoded header values. Address results omit
    /// phrases, comments, groups, and source routes. They may include semantic
    /// ``Subaddress`` components resolved using the mail system's convention.
    public protocol Message {
        /// The number of octets in the Internet Message representation.
        var size: UInt64 { get }

        /// All values for a header, or an empty array if it is absent.
        ///
        /// Implementations must compare `name` using ASCII case-insensitive
        /// semantics and return unfolded, decoded values.
        ///
        /// - Parameter name: A header field name without a trailing colon.
        /// - Returns: Every value for the named field in message order.
        func headerValues(for name: String) -> [String]

        /// Parsed addresses, `[]` for a known address header with no usable
        /// addresses, or `nil` if the field is not address-bearing.
        ///
        /// - Parameter name: A header field name without a trailing colon.
        /// - Returns: Semantic addresses for the field, an empty array when
        ///   none are usable, or `nil` when the field is not address-bearing.
        func addresses(inHeaderNamed name: String) -> [Address]?

        /// A semantic envelope address, or `nil` when the part is unavailable.
        ///
        /// Implementations must compare `part` using ASCII case-insensitive
        /// semantics. RFC 5228 defines the `from` and `to` parts.
        ///
        /// - Parameter part: The requested envelope-part name.
        /// - Returns: The address for that part, the null reverse-path, or
        ///   `nil` when the part is unavailable.
        func envelopeAddress(for part: String) -> EnvelopeAddress?

        /// Whether this execution environment can reject at the protocol level.
        ///
        /// RFC 5429 prohibits offering `ereject` in environments without
        /// SMTP- or LMTP-level rejection. The default implementation is
        /// `false`, preserving existing conformers while making the extension
        /// unavailable until they explicitly opt in.
        var supportsProtocolLevelRejection: Bool { get }

        /// The normalized RFC 5235 spam score from `0` through `10`.
        ///
        /// Zero means the message was not tested or its test status is
        /// unknown. One means tested and clear; values two through nine
        /// represent increasing spam likelihood; ten means definitely spam.
        /// The default implementation returns zero.
        var spamScore: UInt8 { get }

        /// The normalized RFC 5235 spam percentage from `0` through `100`.
        ///
        /// Supply this value when supporting `spamtestplus`. Whether a test
        /// occurred is determined from ``spamScore``, allowing a tested and
        /// clear message to have a percentage of zero. Values one through 99
        /// represent increasing spam likelihood, and 100 means definitely
        /// spam. The default implementation returns zero.
        var spamPercentage: UInt8 { get }

        /// The normalized RFC 5235 virus score from `0` through `5`.
        ///
        /// Zero means the message was not tested or its test status is
        /// unknown. One means clear; two means detected and replaced; three
        /// means detected and cured; four means possibly infected; and five
        /// means definitely infected. The default implementation returns zero.
        var virusScore: UInt8 { get }
    }

    /// A parsed email address used by address and envelope tests.
    public struct Address: Equatable, Hashable, Sendable, Codable {
        /// The complete `addr-spec`, without a phrase, comments, or route.
        public let value: String

        /// The local part to the left of the address's `@` separator.
        public let localPart: String

        /// The domain part to the right of the address's `@` separator.
        public let domain: String

        /// Semantic RFC 5233 subaddress components, when a detail is encoded.
        ///
        /// This value is `nil` when the address contains no detail sub-part or
        /// when the message adapter cannot decompose the address according to
        /// the encompassing mail system's subaddress convention. Sieve does
        /// not infer a separator from ``localPart``.
        public let subaddress: Subaddress?

        /// Creates a semantic address for Sieve comparisons.
        ///
        /// The initializer trusts that the components describe the same
        /// parsed address; it does not parse or validate them.
        ///
        /// - Parameters:
        ///   - value: The complete phrase-free and route-free `addr-spec`.
        ///   - localPart: The address's local part.
        ///   - domain: The address's domain part.
        ///   - subaddress: The semantic user and detail sub-parts when a
        ///     detail is encoded, or `nil` otherwise.
        public init(
            value: String,
            localPart: String,
            domain: String,
            subaddress: Subaddress? = nil
        ) {
            self.value = value
            self.localPart = localPart
            self.domain = domain
            self.subaddress = subaddress
        }
    }

    /// The semantic RFC 5233 sub-parts of an address local part.
    public struct Subaddress: Equatable, Hashable, Sendable, Codable {
        /// The user sub-part of the local part.
        public let user: String

        /// The detail sub-part of the local part.
        ///
        /// An empty string represents an explicitly encoded zero-length
        /// detail and remains distinguishable from an absent ``Subaddress``.
        public let detail: String

        /// Creates semantic subaddress components.
        ///
        /// The initializer does not validate these components against an
        /// address or apply a site-specific separator convention.
        ///
        /// - Parameters:
        ///   - user: The user sub-part of the address local part.
        ///   - detail: The detail sub-part, which may be empty.
        public init(user: String, detail: String) {
            self.user = user
            self.detail = detail
        }
    }

    /// An SMTP-like envelope address.
    public enum EnvelopeAddress: Equatable, Hashable, Sendable {
        /// A non-null envelope address.
        ///
        /// - Parameter address: The parsed envelope address.
        case address(Address)

        /// The empty SMTP reverse-path (`<>`).
        case nullReversePath
    }
}

extension Sieve.Environment {
    /// Indicates by default that the primary domain is unavailable.
    public var domain: String? { nil }

    /// Indicates by default that the host name is unavailable.
    public var host: String? { nil }

    /// Indicates by default that the service location is unavailable.
    public var location: Sieve.EnvironmentLocation? { nil }

    /// Indicates by default that the interpreter name is unavailable.
    public var name: String? { nil }

    /// Indicates by default that the delivery phase is unavailable.
    public var phase: Sieve.EnvironmentPhase? { nil }

    /// Indicates by default that the remote host is unavailable.
    public var remoteHost: String? { nil }

    /// Indicates by default that the remote address is unavailable.
    public var remoteIP: String? { nil }

    /// Indicates by default that the interpreter version is unavailable.
    public var version: String? { nil }

    /// Indicates by default that a vendor-defined item does not exist.
    ///
    /// - Parameter name: The complete vendor item name.
    /// - Returns: Always `nil` in the default implementation.
    public func vendorExtension(_ name: String) -> String? { nil }
}

extension Sieve.Message {
    /// Indicates by default that no spam test result is available.
    public var spamScore: UInt8 { 0 }

    /// Indicates by default that no percentage spam result is available.
    public var spamPercentage: UInt8 { 0 }

    /// Indicates by default that no virus test result is available.
    public var virusScore: UInt8 { 0 }

    /// Indicates by default that protocol-level rejection is unavailable.
    ///
    /// Conforming types override this property only when their action
    /// consumer can perform SMTP- or LMTP-level refusal.
    public var supportsProtocolLevelRejection: Bool { false }

    /// Indicates by default that a header is not address-bearing.
    ///
    /// Conforming types override this method when they provide semantic
    /// address data.
    ///
    /// - Parameter name: A header field name without a trailing colon.
    /// - Returns: Always `nil` in the default implementation.
    public func addresses(inHeaderNamed name: String) -> [Sieve.Address]? { nil }

    /// Indicates by default that envelope data is unavailable.
    ///
    /// Conforming types override this method when they provide envelope data.
    ///
    /// - Parameter part: The requested envelope-part name.
    /// - Returns: Always `nil` in the default implementation.
    public func envelopeAddress(for part: String) -> Sieve.EnvelopeAddress? { nil }
}

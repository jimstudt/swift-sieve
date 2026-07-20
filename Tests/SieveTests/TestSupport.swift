import Foundation
import Testing
@testable import Sieve

struct RFCReference: Sendable {
    enum Status: Sendable {
        case tested
        case deferred
        case notApplicable
    }

    let rfc: Int
    let section: String
    let sentence: String
    let url: String
    let status: Status

    init(
        _ section: String,
        _ sentence: String,
        rfc: Int = 5228,
        status: Status = .tested
    ) {
        self.rfc = rfc
        self.section = section
        self.sentence = sentence
        self.url = "https://www.rfc-editor.org/rfc/rfc\(rfc).html#section-\(section)"
        self.status = status
    }
}

func cites(_ reference: RFCReference) {
    #expect(reference.rfc > 0)
    #expect(!reference.section.isEmpty)
    #expect(!reference.sentence.isEmpty)
    #expect(reference.url.contains("rfc\(reference.rfc).html"))
}

enum RFC5228Coverage {
    static let entries: [RFCReference] = [
        .init("2.1", "Tokens other than strings are considered case-insensitive."),
        .init("2.2", "Whitespace is used to separate tokens."),
        .init("2.3", "Bracketed comments do not nest."),
        .init("2.4.1", "Only non-negative integers are permitted by this specification."),
        .init("2.4.2", "A quoted string starts and ends with a single double quote."),
        .init("2.4.2.1", "A single string is equivalent to a list with a single member."),
        .init("2.7.3", "All implementations MUST support the i;octet and i;ascii-casemap comparators."),
        .init("2.10.2", "An implicit keep is performed in absence of any action that cancels it."),
        .init("3.2", "The require command must be used before anything other than a require."),
        .init("4", "Implementations MUST support the keep, discard, and redirect actions."),
        .init("5.4", "The envelope command is optional.", status: .tested),
        .init("7", "A Sieve script may be transferred in several ways.", status: .notApplicable),
        .init("10", "Implementations must take measures to prevent forwarding loops.", status: .deferred),
    ]
}

enum RFC5429Coverage {
    static let entries: [RFCReference] = [
        .init("2.1", "Sieve implementations that implement the \"ereject\" action must use the \"ereject\" capability string.", rfc: 5429),
        .init("2.1", "The \"ereject\" action cancels the implicit keep and refuses delivery of a message.", rfc: 5429),
        .init("2.1", "The \"reason\" string is a UTF-8 [UTF-8] string specifying the reason for refusal.", rfc: 5429),
        .init("2.2", "Sieve implementations that implement the \"reject\" action must use the \"reject\" capability string.", rfc: 5429),
        .init("2.3", "Implementations MUST NOT silently upgrade \"reject\" actions to \"ereject\" actions in a Sieve script because this might lead to unpleasant changes of behavior not expected by the script owner.", rfc: 5429),
        .init("2.4", "Implementations MUST prohibit the execution of more than one \"reject\" in a Sieve script.", rfc: 5429),
        .init("2.4", "\"reject\" MUST be incompatible with the \"vacation\" action.", rfc: 5429, status: .deferred),
        .init("2.5", "If the SMTP/LMTP server supports RFC 2034 [ENHANCED-CODES], it MUST prepend an appropriate Enhanced Error Code to the \"reason\" text.", rfc: 5429, status: .notApplicable),
    ]
}

enum RFC5231Coverage {
    static let entries: [RFCReference] = [
        .init("1", "The capability string associated with the extension defined in this document is \"relational\".", rfc: 5231),
        .init("3", "The \"i;ascii-numeric\" comparator, as defined in [RFC4790], MUST be supported for any implementation of this extension.", rfc: 5231),
        .init("4.1", "The VALUE match type does a relational comparison between strings.", rfc: 5231),
        .init("4.1", "If there are multiple values on either side or both sides, the test is considered true if any pair is true.", rfc: 5231),
        .init("4.2", "The COUNT match type first determines the number of the specified entities in the message and does a relational comparison of the number of entities, as defined below, to the values specified in the test expression.", rfc: 5231),
        .init("4.2", "The COUNT match type SHOULD only be used with numeric comparators.", rfc: 5231),
        .init("4.2", "The Address Test counts the number of addresses (the number of \"mailbox\" elements, as defined in [RFC2822]) in the specified fields.", rfc: 5231),
        .init("4.2", "The envelope \"from\" will be 0 if the MAIL FROM is empty, or 1 if MAIL FROM is not empty.", rfc: 5231),
        .init("4.2", "The Header Test counts the total number of instances of the specified fields.", rfc: 5231),
        .init("4.2", "In all cases, if more than one field name is specified, the counts for all specified fields are added together to obtain the number for comparison.", rfc: 5231),
        .init("5", "There is no interaction with any other Sieve operations, nor with any known extensions.", rfc: 5231),
    ]
}

enum RFC5233Coverage {
    static let entries: [RFCReference] = [
        .init("3", "The capability string associated with the extension defined in this document is \"subaddress\".", rfc: 5233),
        .init("4", "Test commands that act exclusively on addresses may take the optional tagged arguments \":user\" and \":detail\" to specify what sub-part of the local-part of the address will be acted upon.", rfc: 5233),
        .init("4", "The \":user\" argument specifies the user sub-part of the local-part of an address.", rfc: 5233),
        .init("4", "If the address is not encoded to contain a detail sub-part, then \":user\" specifies the entire left side of the address (equivalent to \":localpart\").", rfc: 5233),
        .init("4", "The \":detail\" argument specifies the detail sub-part of the local-part of an address.", rfc: 5233),
        .init("4", "If the address is not encoded to contain a detail sub-part, then the address fails to match any of the specified keys.", rfc: 5233),
        .init("4", "If a zero-length string is encoded as the detail sub-part, then \":detail\" resolves to the empty value (\"\").", rfc: 5233),
        .init("4", "Implementations MUST make sure that the encoding method used for detailed addresses matches that which is used and/or allowed by the encompassing mail system, otherwise unexpected results might occur.", rfc: 5233),
    ]
}

enum RFC4790Coverage {
    static let entries: [RFCReference] = [
        .init("9.1.1", "The \"i;ascii-numeric\" collation is a simple collation intended for use with arbitrarily-sized, unsigned decimal integer numbers stored as octet strings.", rfc: 4790),
        .init("9.1.1", "Before converting from string to integer, the input string is truncated at the first non-digit character.", rfc: 4790),
        .init("9.1.1", "All input is valid; strings that do not start with a digit represent positive infinity.", rfc: 4790),
        .init("9.1.1", "The equality operation returns \"match\" if the two strings represent the same number (i.e., leading zeroes and trailing non-digits are disregarded), and \"no-match\" if the two strings represent different numbers.", rfc: 4790),
    ]
}

enum RFC5235Coverage {
    static let entries: [RFCReference] = [
        .init("1", "In order to do numeric comparisons against the returned strings, server implementations MUST also support the Sieve relational [RFC5231] extension, in addition to the extensions described here.", rfc: 5235),
        .init("3.1", "The normalized result string is considered to be the value on the left-hand side of the test, and the comparison values given in the test command are considered to be on the right-hand side.", rfc: 5235),
        .init("3.1", "If the underlying spam or virus test was done, the \":count\" of the normalized result will return the numeric value \"1\", whilst if the test was not done, or the Sieve implementation could not determine if a test was done or not done, the \":count\" value will be \"0\" (zero).", rfc: 5235),
        .init("3.2", "Sieve implementations that implement the \"spamtest\" test use an identifier of either \"spamtest\" or \"spamtestplus\" for use with the capability mechanism.", rfc: 5235),
        .init("3.2", "If the \":percent\" argument is used with any spamtest test, then the \"spamtestplus\" capability identifier MUST be present.", rfc: 5235),
        .init("3.2", "The \"spamtest\" test evaluates to true if the normalized spamtest result matches the value.", rfc: 5235),
        .init("3.2.1", "When the \":percent\" argument is not present in the \"spamtest\" test, the normalized result string provided for the left-hand side of the test starts with a numeric value in the range \"0\" (zero) through \"10\", with meanings summarized below:", rfc: 5235),
        .init("3.2.2", "When the \":percent\" argument is present in the \"spamtest\" test, the normalized result string provided for the left-hand side of the test starts with a numeric value in the range \"0\" (zero) through \"100\", with meanings summarized below:", rfc: 5235),
        .init("3.3", "Sieve implementations that implement the \"virustest\" test have an identifier of \"virustest\" for use with the capability mechanism.", rfc: 5235),
        .init("3.3", "The \"virustest\" test evaluates to true if the normalized result string matches the value.", rfc: 5235),
        .init("3.3", "If the message has not been categorized by any virus checking tools, then the virustest result is \"0\".", rfc: 5235),
        .init("4", "Sieve implementations SHOULD ensure that \"spamtest\" and \"virustest\" tests only report spam and virus test results for messages that actually have gone through a legitimate spam or virus check process.", rfc: 5235, status: .notApplicable),
    ]
}

enum RFC5183Coverage {
    static let entries: [RFCReference] = [
        .init("3", "The capability string associated with the extension defined in this document is \"environment\".", rfc: 5183),
        .init("4", "The environment test retrieves the item of environment information specified by the name string and matches it to the values specified in the key-list argument.", rfc: 5183),
        .init("4", "The current message is not a direct source of information for the environment test; the item of information specified by the name string is extracted from the script's operating environment and the key-list argument comes from the script.", rfc: 5183),
        .init("4", "The environment test MUST fail unconditionally if the specified information item does not exist.", rfc: 5183),
        .init("4", "A script MUST NOT fail with an error if the item does not exist.", rfc: 5183),
        .init("4", "The count of an environment test is 0 if the environment information returned is the empty string, or 1 otherwise.", rfc: 5183),
        .init("4.1", "Implementations SHOULD support as many of the items on this initial list as possible.", rfc: 5183),
        .init("4.1", "Possible values are \"pre\", \"during\", and \"post\", referring respectively to processing before, during, and after final delivery has taken place.", rfc: 5183),
        .init("4.2", "Environment item names beginning with \"vnd.\" represent vendor-defined extensions.", rfc: 5183),
        .init("5", "This information may come from an untrusted source.", rfc: 5183, status: .notApplicable),
    ]
}

struct TestMessage: Sieve.Message {
    var size: UInt64
    var headers: [String: [String]]
    var headerAddresses: [String: [Sieve.Address]]
    var envelope: [String: Sieve.EnvelopeAddress]
    var supportsProtocolLevelRejection: Bool
    var spamScore: UInt8
    var spamPercentage: UInt8
    var virusScore: UInt8

    init(
        size: UInt64 = 0,
        headers: [String: [String]] = [:],
        headerAddresses: [String: [Sieve.Address]] = [:],
        envelope: [String: Sieve.EnvelopeAddress] = [:],
        supportsProtocolLevelRejection: Bool = false,
        spamScore: UInt8 = 0,
        spamPercentage: UInt8 = 0,
        virusScore: UInt8 = 0
    ) {
        self.size = size
        self.headers = Dictionary(uniqueKeysWithValues: headers.map { (asciiKey($0.key), $0.value) })
        self.headerAddresses = Dictionary(
            uniqueKeysWithValues: headerAddresses.map { (asciiKey($0.key), $0.value) }
        )
        self.envelope = Dictionary(uniqueKeysWithValues: envelope.map { (asciiKey($0.key), $0.value) })
        self.supportsProtocolLevelRejection = supportsProtocolLevelRejection
        self.spamScore = spamScore
        self.spamPercentage = spamPercentage
        self.virusScore = virusScore
    }

    func headerValues(for name: String) -> [String] {
        headers[asciiKey(name)] ?? []
    }

    func addresses(inHeaderNamed name: String) -> [Sieve.Address]? {
        headerAddresses[asciiKey(name)]
    }

    func envelopeAddress(for part: String) -> Sieve.EnvelopeAddress? {
        envelope[asciiKey(part)]
    }
}

struct TestEnvironment: Sieve.Environment {
    var domain: String?
    var host: String?
    var location: Sieve.EnvironmentLocation?
    var name: String?
    var phase: Sieve.EnvironmentPhase?
    var remoteHost: String?
    var remoteIP: String?
    var version: String?
    var vendorExtensions: [String: String]

    init(
        domain: String? = nil,
        host: String? = nil,
        location: Sieve.EnvironmentLocation? = nil,
        name: String? = nil,
        phase: Sieve.EnvironmentPhase? = nil,
        remoteHost: String? = nil,
        remoteIP: String? = nil,
        version: String? = nil,
        vendorExtensions: [String: String] = [:]
    ) {
        self.domain = domain
        self.host = host
        self.location = location
        self.name = name
        self.phase = phase
        self.remoteHost = remoteHost
        self.remoteIP = remoteIP
        self.version = version
        self.vendorExtensions = vendorExtensions
    }

    func vendorExtension(_ name: String) -> String? {
        vendorExtensions[name]
    }
}

struct JSONMessage: Sieve.Message, Decodable {
    struct Header: Decodable {
        let values: [String]
        let addresses: [Sieve.Address]?
    }

    struct EnvelopeValue: Decodable {
        enum Kind: String, Decodable { case address, nullReversePath }
        let kind: Kind
        let address: Sieve.Address?
    }

    let size: UInt64
    let spamScore: UInt8
    let spamPercentage: UInt8
    let virusScore: UInt8
    private let headers: [String: Header]
    private let envelope: [String: EnvelopeValue]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        size = try container.decode(UInt64.self, forKey: .size)
        spamScore = try container.decodeIfPresent(UInt8.self, forKey: .spamScore) ?? 0
        spamPercentage = try container.decodeIfPresent(UInt8.self, forKey: .spamPercentage) ?? 0
        virusScore = try container.decodeIfPresent(UInt8.self, forKey: .virusScore) ?? 0
        let decodedHeaders = try container.decode([String: Header].self, forKey: .headers)
        headers = Dictionary(uniqueKeysWithValues: decodedHeaders.map { (asciiKey($0.key), $0.value) })
        let decodedEnvelope = try container.decode([String: EnvelopeValue].self, forKey: .envelope)
        envelope = Dictionary(uniqueKeysWithValues: decodedEnvelope.map { (asciiKey($0.key), $0.value) })
    }

    func headerValues(for name: String) -> [String] {
        headers[asciiKey(name)]?.values ?? []
    }

    func addresses(inHeaderNamed name: String) -> [Sieve.Address]? {
        headers[asciiKey(name)]?.addresses
    }

    func envelopeAddress(for part: String) -> Sieve.EnvelopeAddress? {
        guard let value = envelope[asciiKey(part)] else { return nil }
        switch value.kind {
        case .nullReversePath:
            return .nullReversePath
        case .address:
            return value.address.map(Sieve.EnvelopeAddress.address)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case size, spamScore, spamPercentage, virusScore, headers, envelope
    }
}

private func asciiKey(_ value: String) -> String {
    String(decoding: value.utf8.map { byte in
        (0x41...0x5A).contains(byte) ? byte + 0x20 : byte
    }, as: UTF8.self)
}

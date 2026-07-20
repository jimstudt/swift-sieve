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

struct TestMessage: Sieve.Message {
    var size: UInt64
    var headers: [String: [String]]
    var headerAddresses: [String: [Sieve.Address]]
    var envelope: [String: Sieve.EnvelopeAddress]
    var supportsProtocolLevelRejection: Bool

    init(
        size: UInt64 = 0,
        headers: [String: [String]] = [:],
        headerAddresses: [String: [Sieve.Address]] = [:],
        envelope: [String: Sieve.EnvelopeAddress] = [:],
        supportsProtocolLevelRejection: Bool = false
    ) {
        self.size = size
        self.headers = Dictionary(uniqueKeysWithValues: headers.map { (asciiKey($0.key), $0.value) })
        self.headerAddresses = Dictionary(
            uniqueKeysWithValues: headerAddresses.map { (asciiKey($0.key), $0.value) }
        )
        self.envelope = Dictionary(uniqueKeysWithValues: envelope.map { (asciiKey($0.key), $0.value) })
        self.supportsProtocolLevelRejection = supportsProtocolLevelRejection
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
    private let headers: [String: Header]
    private let envelope: [String: EnvelopeValue]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        size = try container.decode(UInt64.self, forKey: .size)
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
        case size, headers, envelope
    }
}

private func asciiKey(_ value: String) -> String {
    String(decoding: value.utf8.map { byte in
        (0x41...0x5A).contains(byte) ? byte + 0x20 : byte
    }, as: UTF8.self)
}

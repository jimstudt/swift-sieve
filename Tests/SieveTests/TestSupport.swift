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
        status: Status = .tested
    ) {
        self.rfc = 5228
        self.section = section
        self.sentence = sentence
        self.url = "https://www.rfc-editor.org/rfc/rfc5228.html#section-\(section)"
        self.status = status
    }
}

func cites(_ reference: RFCReference) {
    #expect(reference.rfc == 5228)
    #expect(!reference.section.isEmpty)
    #expect(!reference.sentence.isEmpty)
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

struct TestMessage: Sieve.Message {
    var size: UInt64
    var headers: [String: [String]]
    var headerAddresses: [String: [Sieve.Address]]
    var envelope: [String: Sieve.EnvelopeAddress]

    init(
        size: UInt64 = 0,
        headers: [String: [String]] = [:],
        headerAddresses: [String: [Sieve.Address]] = [:],
        envelope: [String: Sieve.EnvelopeAddress] = [:]
    ) {
        self.size = size
        self.headers = Dictionary(uniqueKeysWithValues: headers.map { (asciiKey($0.key), $0.value) })
        self.headerAddresses = Dictionary(
            uniqueKeysWithValues: headerAddresses.map { (asciiKey($0.key), $0.value) }
        )
        self.envelope = Dictionary(uniqueKeysWithValues: envelope.map { (asciiKey($0.key), $0.value) })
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

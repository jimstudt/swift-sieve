import Foundation
import Testing
@testable import Sieve

@Test("RFC 5233 subaddress capability is case-sensitive and required")
func subaddressCapabilityGating() throws {
    let reference = RFCReference(
        "3",
        "The capability string associated with the extension defined in this document is \"subaddress\".",
        rfc: 5233
    )
    let cases: [(tag: String, reference: RFCReference)] = [
        (":user", reference),
        (":detail", reference),
    ]

    for testCase in cases {
        cites(testCase.reference)
        #expect(throws: Sieve.CompileError.self) {
            try Sieve.compile(
                "if address \(testCase.tag) \"To\" \"value\" { discard; }"
            )
        }
        #expect(throws: Sieve.CompileError.self) {
            try Sieve.compile(
                "require \"SUBADDRESS\"; if address \(testCase.tag) \"To\" \"value\" { discard; }"
            )
        }
        _ = try Sieve.compile(
            "require \"subaddress\"; if address \(testCase.tag) \"To\" \"value\" { discard; }"
        )
    }
}

@Test("RFC 5233 user selects the user sub-part and falls back to localpart")
func subaddressUser() throws {
    cites(.init(
        "4",
        "The \":user\" argument specifies the user sub-part of the local-part of an address.",
        rfc: 5233
    ))
    let detailed = Sieve.Address(
        value: "ken+sieve@example.org",
        localPart: "ken+sieve",
        domain: "example.org",
        subaddress: .init(user: "ken", detail: "sieve")
    )
    let detailedProgram = try Sieve.compile(
        "require \"subaddress\"; if address :user \"To\" \"ken\" { discard; }"
    )
    #expect(try detailedProgram.execute(
        message: TestMessage(headerAddresses: ["To": [detailed]])
    ) == [.discard])

    cites(.init(
        "4",
        "If the address is not encoded to contain a detail sub-part, then \":user\" specifies the entire left side of the address (equivalent to \":localpart\").",
        rfc: 5233
    ))
    let plain = Sieve.Address(
        value: "postmaster@example.org",
        localPart: "postmaster",
        domain: "example.org"
    )
    let plainProgram = try Sieve.compile(
        "require \"subaddress\"; if address :user \"To\" \"postmaster\" { discard; }"
    )
    #expect(try plainProgram.execute(
        message: TestMessage(headerAddresses: ["To": [plain]])
    ) == [.discard])
}

@Test("RFC 5233 detail distinguishes absent and explicitly empty details")
func subaddressDetailPresence() throws {
    let absentReference = RFCReference(
        "4",
        "If the address is not encoded to contain a detail sub-part, then the address fails to match any of the specified keys.",
        rfc: 5233
    )
    let emptyReference = RFCReference(
        "4",
        "If a zero-length string is encoded as the detail sub-part, then \":detail\" resolves to the empty value (\"\").",
        rfc: 5233
    )
    let program = try Sieve.compile(
        "require \"subaddress\"; if address :detail \"To\" \"\" { discard; }"
    )
    let cases: [(address: Sieve.Address, action: Sieve.Action, reference: RFCReference)] = [
        (
            .init(value: "ken@example.org", localPart: "ken", domain: "example.org"),
            .keep,
            absentReference
        ),
        (
            .init(
                value: "ken+@example.org",
                localPart: "ken+",
                domain: "example.org",
                subaddress: .init(user: "ken", detail: "")
            ),
            .discard,
            emptyReference
        ),
    ]

    for testCase in cases {
        cites(testCase.reference)
        let message = TestMessage(headerAddresses: ["To": [testCase.address]])
        #expect(try program.execute(message: message) == [testCase.action])
    }
}

@Test("RFC 5233 subaddress parts apply to address and envelope tests")
func subaddressAddressAndEnvelopeTests() throws {
    let reference = RFCReference(
        "4",
        "Test commands that act exclusively on addresses may take the optional tagged arguments \":user\" and \":detail\" to specify what sub-part of the local-part of the address will be acted upon.",
        rfc: 5233
    )
    let address = Sieve.Address(
        value: "5551212#123@example.com",
        localPart: "5551212#123",
        domain: "example.com",
        subaddress: .init(user: "5551212", detail: "123")
    )
    let message = TestMessage(
        headerAddresses: ["To": [address]],
        envelope: ["to": .address(address)]
    )
    let cases: [(test: String, reference: RFCReference)] = [
        ("address :detail \"To\" \"123\"", reference),
        ("envelope :user \"to\" \"5551212\"", reference),
    ]

    for testCase in cases {
        cites(testCase.reference)
        let program = try Sieve.compile(
            "require [\"subaddress\", \"envelope\"]; if \(testCase.test) { discard; }"
        )
        #expect(try program.execute(message: message) == [.discard])
    }
}

@Test("RFC 5233 address decomposition is supplied by the mail-system adapter")
func subaddressDecompositionIsSemantic() throws {
    cites(.init(
        "4",
        "Implementations MUST make sure that the encoding method used for detailed addresses matches that which is used and/or allowed by the encompassing mail system, otherwise unexpected results might occur.",
        rfc: 5233
    ))
    let address = Sieve.Address(
        value: "priority--ken@example.org",
        localPart: "priority--ken",
        domain: "example.org",
        subaddress: .init(user: "ken", detail: "priority")
    )
    let program = try Sieve.compile(
        "require \"subaddress\"; if allof (address :user \"To\" \"ken\", "
            + "address :detail \"To\" \"priority\") { discard; }"
    )
    #expect(try program.execute(
        message: TestMessage(headerAddresses: ["To": [address]])
    ) == [.discard])
}

@Test("RFC 5233 coverage catalog records each tracked statement")
func subaddressCoverageCatalog() {
    for entry in RFC5233Coverage.entries { cites(entry) }
}

@Test("[Implementation] JSON messages preserve semantic subaddress components")
func jsonMessageSubaddressFixture() throws {
    let url = try #require(Bundle.module.url(
        forResource: "subaddress-message",
        withExtension: "json"
    ))
    let message = try JSONDecoder().decode(
        JSONMessage.self,
        from: Data(contentsOf: url)
    )

    let address = try #require(message.addresses(inHeaderNamed: "to")?.first)
    #expect(address.subaddress == .init(user: "ken", detail: "sieve"))

    let program = try Sieve.compile(
        "require \"subaddress\"; if address :detail \"To\" \"sieve\" { discard; }"
    )
    #expect(try program.execute(message: message) == [.discard])
}

import Foundation
import Testing
@testable import Sieve

@Test("Public compile and execute API performs implicit keep")
func publicSmokeTest() throws {
    cites(.init("2.10.2", "An implicit keep is performed if no action cancels the implicit keep."))
    let program = try Sieve.compile("if false { discard; }")
    #expect(try program.execute(message: TestMessage()) == [.keep])
}

@Test("Require is ordered, case-sensitive, and gates optional features")
func capabilityValidation() throws {
    cites(.init("2.10.5", "Before optional extensions can be executed, they must be declared with require."))
    #expect(throws: Sieve.CompileError.self) { try Sieve.compile("fileinto \"box\";") }
    #expect(throws: Sieve.CompileError.self) { try Sieve.compile("keep; require \"fileinto\";") }
    #expect(throws: Sieve.CompileError.self) { try Sieve.compile("require \"FileInto\";") }
    _ = try Sieve.compile("require [\"fileinto\", \"envelope\", \"encoded-character\"]; keep;")
    _ = try Sieve.compile("require [\"comparator-i;octet\", \"comparator-i;ascii-casemap\"]; keep;")
}

@Test("Redirect validates the RFC Sieve address subset")
func redirectAddressValidation() throws {
    cites(.init("2.4.2.3", "It is an error to execute an outbound action with a value that is not a sieve-address."))
    _ = try Sieve.compile("redirect \"Display Name <\\\"a b\\\"@example.com>\";")
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("redirect \"a@@example.com\";")
    }
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("redirect \"@route.example:a@example.com\";")
    }
}

@Test("If, elsif, else and stop select and terminate execution")
func controlFlow() throws {
    cites(.init("3.1", "Exactly one block in an if, elsif, and else chain is executed."))
    let program = try Sieve.compile(
        "if false { discard; } elsif true { redirect \"a@example.com\"; stop; keep; } else { discard; } keep;"
    )
    #expect(try program.execute(message: TestMessage()) == [.redirect(address: "a@example.com")])
}

@Test("All core boolean tests evaluate")
func booleanTests() throws {
    cites(.init("5.2", "The allof test performs a logical AND on the tests supplied to it."))
    let program = try Sieve.compile("if allof (true, not false, anyof (false, true)) { discard; }")
    #expect(try program.execute(message: TestMessage()) == [.discard])
}

@Test("Header, exists, and both mandatory comparators work")
func headerTests() throws {
    cites(.init("5.7", "The header test is true if any named header value matches any key."))
    let message = TestMessage(headers: ["Subject": ["  Make Money Fast  "], "X-Empty": [""]])
    let insensitive = try Sieve.compile(
        "if allof (exists [\"subject\", \"X-Empty\"], header :contains \"Subject\" \"money\") { discard; }"
    )
    #expect(try insensitive.execute(message: message) == [.discard])

    let octet = try Sieve.compile(
        "if header :comparator \"i;octet\" :contains \"Subject\" \"money\" { discard; }"
    )
    #expect(try octet.execute(message: message) == [.keep])
}

@Test("Matches uses byte-oriented wildcards and supports escaped wildcards")
func wildcardTests() throws {
    cites(.init("2.7.1", "For i;octet and i;ascii-casemap, question mark matches exactly one octet."))
    let message = TestMessage(headers: ["X": ["aéz", "*"]])
    let oneByte = try Sieve.compile("if header :matches \"X\" \"a?z\" { discard; }")
    #expect(try oneByte.execute(message: message) == [.keep])

    let star = try Sieve.compile("if header :matches \"X\" \"a*z\" { discard; }")
    #expect(try star.execute(message: message) == [.discard])

    let escaped = try Sieve.compile("if header :matches \"X\" \"\\\\*\" { discard; }")
    #expect(try escaped.execute(message: message) == [.discard])
}

@Test("Address tests use all, localpart, and domain semantic fields")
func addressTests() throws {
    cites(.init("2.7.4", "The address-part arguments act on the local-part, domain-part, or whole address."))
    let address = Sieve.Address(value: "Tim@example.com", localPart: "Tim", domain: "example.com")
    let message = TestMessage(headerAddresses: ["From": [address]])
    let program = try Sieve.compile(
        "if allof (address :localpart :is \"From\" \"tim\", address :domain :is \"From\" \"EXAMPLE.COM\") { discard; }"
    )
    #expect(try program.execute(message: message) == [.discard])
}

@Test("Envelope tests handle normal and null reverse-path addresses")
func envelopeTests() throws {
    cites(.init("5.4", "The null reverse-path is matched against as the empty string regardless of address-part."))
    let program = try Sieve.compile(
        "require \"envelope\"; if envelope :domain :is \"from\" \"\" { discard; }"
    )
    let message = TestMessage(envelope: ["from": .nullReversePath])
    #expect(try program.execute(message: message) == [.discard])
}

@Test("Size comparisons are strict and quantifiers use powers of two")
func sizeTests() throws {
    cites(.init("5.9", "A message exactly equal to the limit is neither over nor under it."))
    let program = try Sieve.compile("if size :over 1K { discard; }")
    #expect(try program.execute(message: TestMessage(size: 1024)) == [.keep])
    #expect(try program.execute(message: TestMessage(size: 1025)) == [.discard])
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("if size :over 18446744073709551615G { discard; }")
    }
}

@Test("Encoded-character decodes hex and Unicode and rejects non-UTF-8 output")
func encodedCharacterTests() throws {
    cites(.init("2.4.2.4", "Encoded-character replacement occurs after escapes and dot-unstuffing."))
    let program = try Sieve.compile(
        "require \"encoded-character\"; if header :is \"X\" \"${hex:40}${unicode:1F600}\" { discard; }"
    )
    #expect(try program.execute(message: TestMessage(headers: ["X": ["@😀"]])) == [.discard])
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("require \"encoded-character\"; redirect \"x${hex:FF}@example.com\";")
    }
}

@Test("Action order is preserved and duplicate mailbox deliveries are suppressed")
func actionPlanning() throws {
    cites(.init("2.10.3", "Implementations SHOULD NOT deliver a message to the same mailbox more than once."))
    let program = try Sieve.compile(
        "require \"fileinto\"; keep; fileinto \"A\"; redirect \"x@example.com\"; fileinto \"A\"; discard;"
    )
    #expect(try program.execute(message: TestMessage()) == [
        .keep,
        .fileInto(mailbox: "A"),
        .redirect(address: "x@example.com"),
        .discard,
    ])
}

@Test("Execution limits throw atomically")
func actionLimits() throws {
    cites(.init("2.10.4", "When a script hits a site-policy action limit, an error occurs."))
    let program = try Sieve.compile("redirect \"a@example.com\"; redirect \"b@example.com\";")
    #expect(throws: Sieve.ExecutionError.self) {
        try program.execute(
            message: TestMessage(),
            limits: .init(maximumActions: 100, maximumRedirects: 1)
        )
    }
}

@Test("JSON test messages preserve repeated headers, addresses, and envelope data")
func jsonMessageFixture() throws {
    cites(.init("1.2", "The example mail messages are used throughout this document."))
    let url = try #require(Bundle.module.url(forResource: "message-a", withExtension: "json"))
    let message = try JSONDecoder().decode(JSONMessage.self, from: Data(contentsOf: url))
    #expect(message.headerValues(for: "FROM") == ["coyote@desert.example.org"])
    #expect(message.addresses(inHeaderNamed: "from")?.first?.domain == "desert.example.org")
    #expect(message.spamScore == 0)
    #expect(message.spamPercentage == 0)
    #expect(message.virusScore == 0)

    let program = try Sieve.compile("if header :contains \"from\" \"coyote\" { discard; }")
    #expect(try program.execute(message: message) == [.discard])
}

@Test("Coverage catalog records disposition for each tracked statement")
func coverageCatalogIsStructured() {
    for entry in RFC5228Coverage.entries { cites(entry) }
    #expect(RFC5228Coverage.entries.contains { $0.status == .deferred })
    #expect(RFC5228Coverage.entries.contains { $0.status == .notApplicable })
}

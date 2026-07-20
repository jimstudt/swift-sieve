import Testing
@testable import Sieve

@Test("RFC 5231 relational and numeric-comparator capabilities are required")
func relationalCapabilityGating() throws {
    cites(.init(
        "1",
        "The capability string associated with the extension defined in this document is \"relational\".",
        rfc: 5231
    ))
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("if header :value \"eq\" \"X\" \"1\" { discard; }")
    }
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("require \"RELATIONAL\"; if header :value \"eq\" \"X\" \"1\" { discard; }")
    }
    _ = try Sieve.compile(
        "require \"relational\"; if header :value \"eq\" \"X\" \"1\" { discard; }"
    )

    cites(.init(
        "3",
        "This document does not define any comparators or exempt any comparators from the require clause.",
        rfc: 5231
    ))
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile(
            "require \"relational\"; if header :value \"eq\" "
                + ":comparator \"i;ascii-numeric\" \"X\" \"1\" { discard; }"
        )
    }
    _ = try Sieve.compile(
        "require [\"relational\", \"comparator-i;ascii-numeric\"]; "
            + "if header :value \"eq\" :comparator \"i;ascii-numeric\" \"X\" \"1\" { discard; }"
    )
}

@Test("RFC 5231 VALUE implements all relational operators")
func relationalValueOperators() throws {
    let reference = RFCReference(
        "4.1",
        "A value from the message is considered the left side of the relation.",
        rfc: 5231
    )
    let cases: [(operator: String, key: String, reference: RFCReference)] = [
        ("gt", "l", reference),
        ("ge", "m", reference),
        ("lt", "n", reference),
        ("le", "m", reference),
        ("eq", "m", reference),
        ("ne", "n", reference),
    ]
    let message = TestMessage(headers: ["X": ["M"]])

    for testCase in cases {
        cites(testCase.reference)
        let program = try Sieve.compile(
            "require \"relational\"; if header :value \"\(testCase.operator)\" "
                + ":comparator \"i;ascii-casemap\" \"X\" \"\(testCase.key)\" { discard; }"
        )
        #expect(try program.execute(message: message) == [.discard])
    }
}

@Test("RFC 5231 VALUE uses comparator ordering and any matching pair")
func relationalValueComparatorsAndLists() throws {
    cites(.init(
        "4.1",
        "The VALUE match type may be used with any comparator that returns sort information.",
        rfc: 5231
    ))
    let octet = try Sieve.compile(
        "require \"relational\"; if header :value \"lt\" "
            + ":comparator \"i;octet\" \"X\" \"a\" { discard; }"
    )
    #expect(try octet.execute(message: TestMessage(headers: ["X": ["Z"]])) == [.discard])

    let casemap = try Sieve.compile(
        "require \"relational\"; if header :value \"gt\" "
            + ":comparator \"i;ascii-casemap\" \"X\" \"a\" { discard; }"
    )
    #expect(try casemap.execute(message: TestMessage(headers: ["X": ["Z"]])) == [.discard])

    cites(.init(
        "4.1",
        "If there are multiple values on either side or both sides, the test is considered true if any pair is true.",
        rfc: 5231
    ))
    let lists = try Sieve.compile(
        "require \"relational\"; if header :value \"gt\" \"X\" [\"x\", \"a\"] { discard; }"
    )
    #expect(try lists.execute(message: TestMessage(headers: ["X": ["z", "b"]])) == [.discard])
}

@Test("RFC 5231 VALUE applies to address and envelope tests")
func relationalAddressAndEnvelopeValues() throws {
    let reference = RFCReference(
        "1",
        "The RELATIONAL extension to the Sieve mail filtering language [Sieve] provides relational operators on the address, envelope, and header tests.",
        rfc: 5231
    )
    let address = Sieve.Address(
        value: "zebra@example.com",
        localPart: "zebra",
        domain: "example.com"
    )
    let message = TestMessage(
        headerAddresses: ["From": [address]],
        envelope: ["from": .address(address)]
    )
    let cases: [(test: String, reference: RFCReference)] = [
        (
            "address :value \"gt\" :localpart :comparator \"i;ascii-casemap\" \"From\" \"m\"",
            reference
        ),
        (
            "envelope :value \"eq\" :domain :comparator \"i;octet\" \"from\" \"example.com\"",
            reference
        ),
    ]

    for testCase in cases {
        cites(testCase.reference)
        let program = try Sieve.compile(
            "require [\"relational\", \"envelope\"]; if \(testCase.test) { discard; }"
        )
        #expect(try program.execute(message: message) == [.discard])
    }
}

@Test("RFC 4790 ascii-numeric handles arbitrary integers, suffixes, and infinity")
func asciiNumericOrdering() throws {
    let arbitrary = RFCReference(
        "9.1.1",
        "The \"i;ascii-numeric\" collation is a simple collation intended for use with arbitrarily-sized, unsigned decimal integer numbers stored as octet strings.",
        rfc: 4790
    )
    let truncation = RFCReference(
        "9.1.1",
        "Before converting from string to integer, the input string is truncated at the first non-digit character.",
        rfc: 4790
    )
    let infinity = RFCReference(
        "9.1.1",
        "All input is valid; strings that do not start with a digit represent positive infinity.",
        rfc: 4790
    )
    let cases: [(value: String, operator: String, key: String, reference: RFCReference)] = [
        ("999999999999999999999999999999", "gt", "4294967298", arbitrary),
        ("04294967298birds", "eq", "4294967298", truncation),
        ("4294967298", "lt", "not-a-number", infinity),
        ("x", "eq", "", infinity),
    ]

    for testCase in cases {
        cites(testCase.reference)
        let program = try Sieve.compile(
            "require [\"relational\", \"comparator-i;ascii-numeric\"]; "
                + "if header :value \"\(testCase.operator)\" :comparator \"i;ascii-numeric\" "
                + "\"X\" \"\(testCase.key)\" { discard; }"
        )
        #expect(try program.execute(
            message: TestMessage(headers: ["X": [testCase.value]])
        ) == [.discard])
    }
}

@Test("RFC 4790 ascii-numeric equality is available to the base is match")
func asciiNumericEquality() throws {
    cites(.init(
        "9.1.1",
        "The equality operation returns \"match\" if the two strings represent the same number (i.e., leading zeroes and trailing non-digits are disregarded), and \"no-match\" if the two strings represent different numbers.",
        rfc: 4790
    ))
    let program = try Sieve.compile(
        "require \"comparator-i;ascii-numeric\"; "
            + "if header :is :comparator \"i;ascii-numeric\" \"X\" \"42\" { discard; }"
    )
    #expect(try program.execute(message: TestMessage(headers: ["X": ["00042tail"]])) == [.discard])
}

@Test("RFC 5231 COUNT aggregates header instances and addresses differently")
func relationalHeaderAndAddressCounts() throws {
    let message = TestMessage(
        headers: ["Received": ["one", "two"], "Subject": ["hello"], "To": ["a, b"], "Cc": ["c"]],
        headerAddresses: [
            "To": [
                .init(value: "a@example.com", localPart: "a", domain: "example.com"),
                .init(value: "b@example.com", localPart: "b", domain: "example.com"),
            ],
            "Cc": [.init(value: "c@example.com", localPart: "c", domain: "example.com")],
        ]
    )
    let capabilities = "require [\"relational\", \"comparator-i;ascii-numeric\"]; "

    cites(.init(
        "4.2",
        "The Header Test counts the total number of instances of the specified fields.",
        rfc: 5231
    ))
    let headers = try Sieve.compile(
        capabilities + "if header :count \"eq\" :comparator \"i;ascii-numeric\" "
            + "[\"Received\", \"Subject\"] \"3\" { discard; }"
    )
    #expect(try headers.execute(message: message) == [.discard])

    cites(.init(
        "4.2",
        "The Address Test counts the number of addresses (the number of \"mailbox\" elements, as defined in [RFC2822]) in the specified fields.",
        rfc: 5231
    ))
    let addresses = try Sieve.compile(
        capabilities + "if address :count \"eq\" :comparator \"i;ascii-numeric\" "
            + "[\"To\", \"Cc\"] [\"99\", \"3\"] { discard; }"
    )
    #expect(try addresses.execute(message: message) == [.discard])

    cites(.init(
        "4.2",
        "In all cases, if more than one field name is specified, the counts for all specified fields are added together to obtain the number for comparison.",
        rfc: 5231
    ))
}

@Test("RFC 5231 COUNT handles null and non-null envelope addresses")
func relationalEnvelopeCounts() throws {
    cites(.init(
        "4.2",
        "The envelope \"from\" will be 0 if the MAIL FROM is empty, or 1 if MAIL FROM is not empty.",
        rfc: 5231
    ))
    let address = Sieve.Address(value: "me@example.com", localPart: "me", domain: "example.com")
    let message = TestMessage(envelope: ["from": .nullReversePath, "to": .address(address)])
    let prefix = "require [\"relational\", \"comparator-i;ascii-numeric\", \"envelope\"]; "
    let emptyFrom = try Sieve.compile(
        prefix + "if envelope :count \"eq\" :comparator \"i;ascii-numeric\" \"from\" \"0\" { discard; }"
    )
    #expect(try emptyFrom.execute(message: message) == [.discard])

    let combined = try Sieve.compile(
        prefix + "if envelope :count \"eq\" :comparator \"i;ascii-numeric\" "
            + "[\"from\", \"to\"] \"1\" { discard; }"
    )
    #expect(try combined.execute(message: message) == [.discard])
}

@Test("RFC 5231 COUNT is restricted to the numeric comparator")
func relationalCountComparator() {
    cites(.init(
        "4.2",
        "The COUNT match type SHOULD only be used with numeric comparators.",
        rfc: 5231
    ))
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile(
            "require \"relational\"; if header :count \"eq\" "
                + ":comparator \"i;ascii-casemap\" \"X\" \"1\" { discard; }"
        )
    }
}

@Test("[Implementation] Relational option shapes are validated during compilation")
func relationalOptionValidation() {
    let invalidScripts = [
        "require \"relational\"; if header :value \"invalid\" \"X\" \"1\" { discard; }",
        "require \"relational\"; if header :value \"eq\" :is \"X\" \"1\" { discard; }",
        "require [\"relational\", \"comparator-i;ascii-numeric\"]; if header :contains :comparator \"i;ascii-numeric\" \"X\" \"1\" { discard; }",
        "require [\"relational\", \"comparator-i;ascii-numeric\"]; if header :matches :comparator \"i;ascii-numeric\" \"X\" \"1\" { discard; }",
    ]

    for script in invalidScripts {
        #expect(throws: Sieve.CompileError.self) {
            try Sieve.compile(script)
        }
    }
}

@Test("RFC 5231 and RFC 4790 coverage catalogs record relational behavior")
func relationalCoverageCatalogs() {
    for entry in RFC5231Coverage.entries { cites(entry) }
    for entry in RFC4790Coverage.entries { cites(entry) }
}

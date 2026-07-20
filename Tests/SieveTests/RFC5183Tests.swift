import Testing
@testable import Sieve

@Test("RFC 5183 environment capability is required")
func environmentCapabilityGating() throws {
    cites(.init(
        "3",
        "The capability string associated with the extension defined in this document is \"environment\".",
        rfc: 5183
    ))
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("if environment \"domain\" \"example.com\" { discard; }")
    }
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile(
            "require \"ENVIRONMENT\"; if environment \"domain\" \"example.com\" { discard; }"
        )
    }
    _ = try Sieve.compile(
        "require \"environment\"; if environment \"domain\" \"example.com\" { discard; }"
    )
}

@Test("RFC 5183 exposes all initial standard environment items")
func standardEnvironmentItems() throws {
    let reference = RFCReference(
        "4.1",
        "Implementations SHOULD support as many of the items on this initial list as possible.",
        rfc: 5183
    )
    let environment = TestEnvironment(
        domain: "example.com",
        host: "mx.example.com",
        location: .messageStore,
        name: "Swift Sieve",
        phase: .during,
        remoteHost: "sender.example.net",
        remoteIP: "[IPv6:2001:db8::1]",
        version: "1.2.3"
    )
    let cases: [(item: String, value: String, reference: RFCReference)] = [
        ("domain", "example.com", reference),
        ("host", "mx.example.com", reference),
        ("location", "MS", reference),
        ("name", "Swift Sieve", reference),
        ("phase", "during", reference),
        ("remote-host", "sender.example.net", reference),
        ("remote-ip", "[IPv6:2001:db8::1]", reference),
        ("version", "1.2.3", reference),
    ]

    for testCase in cases {
        cites(testCase.reference)
        let program = try Sieve.compile(
            "require \"environment\"; if environment :comparator \"i;octet\" "
                + "\"\(testCase.item)\" \"\(testCase.value)\" { discard; }"
        )
        #expect(try program.execute(
            message: TestMessage(),
            environment: environment
        ) == [.discard])
    }
}

@Test("RFC 5183 phase and location have strongly typed string representations")
func typedEnvironmentItems() {
    let phaseReference = RFCReference(
        "4.1",
        "Possible values are \"pre\", \"during\", and \"post\", referring respectively to processing before, during, and after final delivery has taken place.",
        rfc: 5183
    )
    cites(phaseReference)
    #expect(Sieve.EnvironmentPhase.pre.rawValue == "pre")
    #expect(Sieve.EnvironmentPhase.during.rawValue == "during")
    #expect(Sieve.EnvironmentPhase.post.rawValue == "post")

    let locationReference = RFCReference(
        "4.1",
        "Possible values are \"MTA\", meaning the Sieve is being evaluated by a Message Transfer Agent, \"MDA\", meaning evaluation is being performed by a Mail Delivery Agent, \"MUA\", meaning evaluation is being performed by a Mail User Agent, and \"MS\", meaning evaluation is being performed by a Message Store.",
        rfc: 5183
    )
    let locations: [(Sieve.EnvironmentLocation, String, RFCReference)] = [
        (.messageTransferAgent, "MTA", locationReference),
        (.mailDeliveryAgent, "MDA", locationReference),
        (.mailUserAgent, "MUA", locationReference),
        (.messageStore, "MS", locationReference),
    ]
    for (location, spelling, reference) in locations {
        cites(reference)
        #expect(location.rawValue == spelling)
    }
}

@Test("RFC 5183 missing environment items fail the test without an error")
func missingEnvironmentItems() throws {
    let missingReference = RFCReference(
        "4",
        "The environment test MUST fail unconditionally if the specified information item does not exist.",
        rfc: 5183
    )
    let noErrorReference = RFCReference(
        "4",
        "A script MUST NOT fail with an error if the item does not exist.",
        rfc: 5183
    )
    let cases: [(environment: (any Sieve.Environment)?, item: String, reference: RFCReference)] = [
        (nil, "domain", missingReference),
        (DefaultEnvironment(), "domain", noErrorReference),
        (TestEnvironment(), "future-standard-item", noErrorReference),
        (TestEnvironment(), "vnd.example.missing", noErrorReference),
    ]

    for testCase in cases {
        cites(testCase.reference)
        let program = try Sieve.compile(
            "require \"environment\"; if environment \"\(testCase.item)\" \"anything\" { discard; }"
        )
        #expect(try program.execute(
            message: TestMessage(),
            environment: testCase.environment
        ) == [.keep])
    }
}

@Test("RFC 5183 environment tests do not read values from the message")
func environmentIsSeparateFromMessage() throws {
    cites(.init(
        "4",
        "The current message is not a direct source of information for the environment test; the item of information specified by the name string is extracted from the script's operating environment and the key-list argument comes from the script.",
        rfc: 5183
    ))
    let program = try Sieve.compile(
        "require \"environment\"; if environment \"domain\" \"example.com\" { discard; }"
    )
    let message = TestMessage(headers: ["Domain": ["example.com"]])
    #expect(try program.execute(message: message) == [.keep])
}

@Test("RFC 5183 distinguishes empty environment values from missing items")
func emptyEnvironmentItems() throws {
    cites(.init(
        "4",
        "The count of an environment test is 0 if the environment information returned is the empty string, or 1 otherwise.",
        rfc: 5183
    ))
    let environment = TestEnvironment(remoteHost: "", version: "1")
    let prefix = "require [\"environment\", \"relational\", \"comparator-i;ascii-numeric\"]; "
    let empty = try Sieve.compile(
        prefix + "if environment :count \"eq\" :comparator \"i;ascii-numeric\" "
            + "\"remote-host\" \"0\" { discard; }"
    )
    #expect(try empty.execute(message: TestMessage(), environment: environment) == [.discard])

    let nonempty = try Sieve.compile(
        prefix + "if environment :count \"eq\" :comparator \"i;ascii-numeric\" "
            + "\"version\" \"1\" { discard; }"
    )
    #expect(try nonempty.execute(message: TestMessage(), environment: environment) == [.discard])

    let missing = try Sieve.compile(
        prefix + "if environment :count \"eq\" :comparator \"i;ascii-numeric\" "
            + "\"domain\" \"0\" { discard; }"
    )
    #expect(try missing.execute(message: TestMessage(), environment: environment) == [.keep])
}

@Test("RFC 5183 present items always contain the empty string")
func presentEnvironmentContainsEmptyString() throws {
    cites(.init(
        "4",
        "only succeeds if \"item\" is known to the implementation, and always succeeds if it is.",
        rfc: 5183
    ))
    let program = try Sieve.compile(
        "require \"environment\"; if environment :contains \"domain\" \"\" { discard; }"
    )
    #expect(try program.execute(
        message: TestMessage(),
        environment: TestEnvironment(domain: "example.com")
    ) == [.discard])
    #expect(try program.execute(
        message: TestMessage(),
        environment: TestEnvironment()
    ) == [.keep])
}

@Test("RFC 5183 vendor-defined items are supplied by the environment protocol")
func vendorEnvironmentItems() throws {
    cites(.init(
        "4.2",
        "Environment item names beginning with \"vnd.\" represent vendor-defined extensions.",
        rfc: 5183
    ))
    let environment = TestEnvironment(vendorExtensions: ["vnd.example.queue": "bulk"])
    let program = try Sieve.compile(
        "require \"environment\"; if environment \"vnd.example.queue\" \"bulk\" { discard; }"
    )
    #expect(try program.execute(message: TestMessage(), environment: environment) == [.discard])
}

@Test("RFC 5183 environment values support relational matching")
func relationalEnvironmentValues() throws {
    cites(.init(
        "4",
        "The environment test retrieves the item of environment information specified by the name string and matches it to the values specified in the key-list argument.",
        rfc: 5183
    ))
    let program = try Sieve.compile(
        "require [\"environment\", \"relational\", \"comparator-i;ascii-numeric\"]; "
            + "if environment :value \"gt\" :comparator \"i;ascii-numeric\" "
            + "\"version\" [\"20\", \"3\"] { discard; }"
    )
    #expect(try program.execute(
        message: TestMessage(),
        environment: TestEnvironment(version: "12")
    ) == [.discard])
}

@Test("[Implementation] Environment test shapes are validated during compilation")
func environmentTestShapes() {
    let invalidScripts = [
        "require \"environment\"; if environment \"domain\" { discard; }",
        "require \"environment\"; if environment [\"domain\"] \"example.com\" { discard; }",
        "require \"environment\"; if environment \"domain\" [] { discard; }",
    ]

    for script in invalidScripts {
        #expect(throws: Sieve.CompileError.self) {
            try Sieve.compile(script)
        }
    }
}

@Test("RFC 5183 coverage catalog records implemented and delegated behavior")
func rfc5183CoverageCatalog() {
    for entry in RFC5183Coverage.entries { cites(entry) }
    #expect(RFC5183Coverage.entries.contains { $0.status == .notApplicable })
}

private struct DefaultEnvironment: Sieve.Environment {}

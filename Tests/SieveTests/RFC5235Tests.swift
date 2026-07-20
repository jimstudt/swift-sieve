import Testing
@testable import Sieve

@Test("RFC 5235 spamtest and spamtestplus capability gating")
func spamtestCapabilityGating() throws {
    cites(.init(
        "3.2",
        "Sieve implementations that implement the \"spamtest\" test use an identifier of either \"spamtest\" or \"spamtestplus\" for use with the capability mechanism.",
        rfc: 5235
    ))
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("if spamtest \"0\" { discard; }")
    }
    _ = try Sieve.compile("require \"spamtest\"; if spamtest \"0\" { discard; }")
    _ = try Sieve.compile("require \"spamtestplus\"; if spamtest \"0\" { discard; }")
    _ = try Sieve.compile(
        "require [\"spamtest\", \"spamtestplus\"]; if spamtest \"0\" { discard; }"
    )

    cites(.init(
        "3.2",
        "If the \":percent\" argument is used with any spamtest test, then the \"spamtestplus\" capability identifier MUST be present.",
        rfc: 5235
    ))
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("require \"spamtest\"; if spamtest :percent \"0\" { discard; }")
    }
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("require \"SPAMTESTPLUS\"; if spamtest :percent \"0\" { discard; }")
    }
    _ = try Sieve.compile(
        "require \"spamtestplus\"; if spamtest :percent \"0\" { discard; }"
    )
}

@Test("RFC 5235 virustest capability gating")
func virustestCapabilityGating() throws {
    cites(.init(
        "3.3",
        "Sieve implementations that implement the \"virustest\" test have an identifier of \"virustest\" for use with the capability mechanism.",
        rfc: 5235
    ))
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("if virustest \"0\" { discard; }")
    }
    _ = try Sieve.compile("require \"virustest\"; if virustest \"0\" { discard; }")
}

@Test("RFC 5235 spamtest exposes normalized and percentage scores")
func spamtestScores() throws {
    let normalizedReference = RFCReference(
        "3.2.1",
        "When the \":percent\" argument is not present in the \"spamtest\" test, the normalized result string provided for the left-hand side of the test starts with a numeric value in the range \"0\" (zero) through \"10\", with meanings summarized below:",
        rfc: 5235
    )
    let percentageReference = RFCReference(
        "3.2.2",
        "When the \":percent\" argument is present in the \"spamtest\" test, the normalized result string provided for the left-hand side of the test starts with a numeric value in the range \"0\" (zero) through \"100\", with meanings summarized below:",
        rfc: 5235
    )
    let cases: [(source: String, message: TestMessage, reference: RFCReference)] = [
        (
            "require \"spamtest\"; if spamtest \"7\" { discard; }",
            TestMessage(spamScore: 7, spamPercentage: 63),
            normalizedReference
        ),
        (
            "require \"spamtestplus\"; if spamtest :percent \"63\" { discard; }",
            TestMessage(spamScore: 7, spamPercentage: 63),
            percentageReference
        ),
    ]

    for testCase in cases {
        cites(testCase.reference)
        let program = try Sieve.compile(testCase.source)
        #expect(try program.execute(message: testCase.message) == [.discard])
    }
}

@Test("RFC 5235 virustest exposes its normalized score")
func virustestScores() throws {
    cites(.init(
        "3.3",
        "The \"virustest\" test evaluates to true if the normalized result string matches the value.",
        rfc: 5235
    ))
    let program = try Sieve.compile(
        "require \"virustest\"; if virustest \"4\" { discard; }"
    )
    #expect(try program.execute(message: TestMessage(virusScore: 4)) == [.discard])
}

@Test("RFC 5235 scores support relational numeric comparisons")
func statusRelationalComparisons() throws {
    cites(.init(
        "1",
        "In order to do numeric comparisons against the returned strings, server implementations MUST also support the Sieve relational [RFC5231] extension, in addition to the extensions described here.",
        rfc: 5235
    ))
    let capabilities = "require [\"spamtestplus\", \"virustest\", \"relational\", \"comparator-i;ascii-numeric\"]; "
    let program = try Sieve.compile(
        capabilities
            + "if allof (spamtest :value \"ge\" :comparator \"i;ascii-numeric\" \"5\", "
            + "spamtest :percent :value \"lt\" :comparator \"i;ascii-numeric\" \"80\", "
            + "virustest :value \"eq\" :comparator \"i;ascii-numeric\" \"1\") { discard; }"
    )
    let message = TestMessage(spamScore: 7, spamPercentage: 63, virusScore: 1)
    #expect(try program.execute(message: message) == [.discard])
}

@Test("RFC 5235 count distinguishes untested from tested-clear spam")
func statusCountMatching() throws {
    let reference = RFCReference(
        "3.1",
        "If the underlying spam or virus test was done, the \":count\" of the normalized result will return the numeric value \"1\", whilst if the test was not done, or the Sieve implementation could not determine if a test was done or not done, the \":count\" value will be \"0\" (zero).",
        rfc: 5235
    )
    let capabilities = "require [\"spamtestplus\", \"virustest\", \"relational\", \"comparator-i;ascii-numeric\"]; "
    let cases: [(test: String, message: TestMessage, reference: RFCReference)] = [
        (
            "spamtest :count \"eq\" :comparator \"i;ascii-numeric\" \"0\"",
            TestMessage(),
            reference
        ),
        (
            "spamtest :percent :count \"eq\" :comparator \"i;ascii-numeric\" \"1\"",
            TestMessage(spamScore: 1, spamPercentage: 0),
            reference
        ),
        (
            "virustest :count \"eq\" :comparator \"i;ascii-numeric\" \"1\"",
            TestMessage(virusScore: 1),
            reference
        ),
    ]

    for testCase in cases {
        cites(testCase.reference)
        let program = try Sieve.compile(capabilities + "if \(testCase.test) { discard; }")
        #expect(try program.execute(message: testCase.message) == [.discard])
    }
}

@Test("RFC 5235 default Message scores represent not tested")
func defaultStatusScores() throws {
    cites(.init(
        "3.3",
        "If the message has not been categorized by any virus checking tools, then the virustest result is \"0\".",
        rfc: 5235
    ))
    let program = try Sieve.compile(
        "require [\"spamtest\", \"virustest\"]; "
            + "if allof (spamtest \"0\", virustest \"0\") { discard; }"
    )
    #expect(try program.execute(message: DefaultStatusMessage()) == [.discard])
}

@Test("[Implementation] Message scores outside RFC 5235 ranges fail atomically")
func invalidStatusScores() throws {
    let cases: [(source: String, message: TestMessage)] = [
        ("require \"spamtest\"; if spamtest \"0\" { discard; }", TestMessage(spamScore: 11)),
        (
            "require \"spamtestplus\"; if spamtest :percent \"0\" { discard; }",
            TestMessage(spamScore: 1, spamPercentage: 101)
        ),
        (
            "require \"spamtestplus\"; if spamtest :percent \"0\" { discard; }",
            TestMessage(spamScore: 0, spamPercentage: 1)
        ),
        ("require \"virustest\"; if virustest \"0\" { discard; }", TestMessage(virusScore: 6)),
    ]

    for testCase in cases {
        let program = try Sieve.compile(testCase.source)
        #expect(throws: Sieve.ExecutionError.self) {
            try program.execute(message: testCase.message)
        }
    }
}

@Test("[Implementation] RFC 5235 test shapes are validated during compilation")
func statusTestShapes() {
    let invalidScripts = [
        "require \"spamtestplus\"; if spamtest :percent :percent \"0\" { discard; }",
        "require \"spamtest\"; if spamtest [\"0\", \"1\"] { discard; }",
        "require \"virustest\"; if virustest [\"0\", \"1\"] { discard; }",
        "require \"spamtestplus\"; if spamtestplus \"0\" { discard; }",
    ]

    for script in invalidScripts {
        #expect(throws: Sieve.CompileError.self) {
            try Sieve.compile(script)
        }
    }
}

@Test("RFC 5235 coverage catalog records implemented and delegated behavior")
func rfc5235CoverageCatalog() {
    for entry in RFC5235Coverage.entries { cites(entry) }
    #expect(RFC5235Coverage.entries.contains { $0.status == .notApplicable })
}

private struct DefaultStatusMessage: Sieve.Message {
    let size: UInt64 = 0

    func headerValues(for name: String) -> [String] { [] }
}

import Testing
@testable import Sieve

@Test("RFC 5429 capabilities are case-sensitive, independent, and required")
func rejectionCapabilityGating() throws {
    cites(.init(
        "2.1",
        "Sieve implementations that implement the \"ereject\" action must use the \"ereject\" capability string.",
        rfc: 5429
    ))
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("ereject \"No\";")
    }
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("require \"EREJECT\"; ereject \"No\";")
    }
    _ = try Sieve.compile("require \"ereject\"; ereject \"No\";")

    cites(.init(
        "2.2",
        "Sieve implementations that implement the \"reject\" action must use the \"reject\" capability string.",
        rfc: 5429
    ))
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("reject \"No\";")
    }
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile("require \"ereject\"; reject \"No\";")
    }
    _ = try Sieve.compile("require \"reject\"; reject \"No\";")
}

@Test("RFC 5429 refusal actions preserve UTF-8 reasons and cancel implicit keep")
func rejectionActionPlans() throws {
    cites(.init(
        "2.1",
        "The \"reason\" string is a UTF-8 [UTF-8] string specifying the reason for refusal.",
        rfc: 5429
    ))
    cites(.init(
        "2.1",
        "The \"ereject\" action cancels the implicit keep and refuses delivery of a message.",
        rfc: 5429
    ))

    let ereject = try Sieve.compile("require \"ereject\"; ereject \"Refusé 🐦\";")
    #expect(try ereject.execute(
        message: TestMessage(supportsProtocolLevelRejection: true)
    ) == [.ereject(reason: "Refusé 🐦")])

    cites(.init(
        "2.2",
        "The \"reject\" action cancels the implicit keep and refuses delivery of a message.",
        rfc: 5429
    ))
    let reject = try Sieve.compile("require \"reject\"; reject \"Refusé 🐦\";")
    #expect(try reject.execute(message: TestMessage()) == [.reject(reason: "Refusé 🐦")])
}

@Test("RFC 5429 ereject requires a protocol-level rejection environment")
func erejectEnvironment() throws {
    cites(.init(
        "2.1",
        "The \"ereject\" action MUST NOT be available in environments that do not support protocol-level rejection, e.g., an MUA, and MUST be available in all other environments that support the \"reject\" action.",
        rfc: 5429
    ))
    let program = try Sieve.compile("require \"ereject\"; ereject \"No\";")

    do {
        _ = try program.execute(message: TestMessage())
        Issue.record("expected an execution error")
    } catch {
        #expect(error.category == .semantic)
        #expect(error.location == .init(utf8Offset: 19, line: 1, column: 20))
    }
}

@Test("RFC 5429 reject is never silently upgraded")
func rejectIsNotUpgraded() throws {
    cites(.init(
        "2.3",
        "Implementations MUST NOT silently upgrade \"reject\" actions to \"ereject\" actions in a Sieve script because this might lead to unpleasant changes of behavior not expected by the script owner.",
        rfc: 5429
    ))
    let program = try Sieve.compile("require \"reject\"; reject \"No\";")
    let message = TestMessage(supportsProtocolLevelRejection: true)
    #expect(try program.execute(message: message) == [.reject(reason: "No")])
}

@Test("RFC 5429 prohibits multiple executed refusal actions")
func multipleRejectionsFailAtomically() throws {
    let reference = RFCReference(
        "2.4",
        "Implementations MUST prohibit the execution of more than one \"reject\" in a Sieve script.",
        rfc: 5429
    )
    let cases = [
        ("reject", "reject", reference),
        ("reject", "ereject", reference),
        ("ereject", "reject", reference),
        ("ereject", "ereject", reference),
    ]

    for (first, second, reference) in cases {
        cites(reference)
        let program = try Sieve.compile(
            "require [\"reject\", \"ereject\"]; \(first) \"one\"; \(second) \"two\";"
        )
        do {
            _ = try program.execute(
                message: TestMessage(supportsProtocolLevelRejection: true)
            )
            Issue.record("expected an execution error for \(first), \(second)")
        } catch {
            #expect(error.category == .semantic)
        }
    }
}

@Test("RFC 5429 permits multiple refusal commands when only one executes")
func unexecutedRejectionIsAllowed() throws {
    cites(.init(
        "2.4",
        "Implementations MUST prohibit the execution of more than one \"reject\" in a Sieve script.",
        rfc: 5429
    ))
    let program = try Sieve.compile(
        "require [\"reject\", \"ereject\"]; if true { reject \"one\"; } else { ereject \"two\"; }"
    )

    #expect(try program.execute(message: TestMessage()) == [.reject(reason: "one")])
}

@Test("[Implementation] RFC 5429 refusal actions require exactly one string")
func rejectionCommandShapes() {
    let invalidScripts = [
        "require \"reject\"; reject;",
        "require \"reject\"; reject \"one\" \"two\";",
        "require \"ereject\"; ereject;",
        "require \"ereject\"; ereject \"one\" \"two\";",
    ]

    for script in invalidScripts {
        #expect(throws: Sieve.CompileError.self) {
            try Sieve.compile(script)
        }
    }
}

@Test("[Implementation] RFC 5429 delivery actions remain available for archival policy")
func rejectionAndDeliveryPlanning() throws {
    let program = try Sieve.compile(
        "require [\"reject\", \"fileinto\"]; reject \"No\"; fileinto \"Rejected\";"
    )
    #expect(try program.execute(message: TestMessage()) == [
        .reject(reason: "No"),
        .fileInto(mailbox: "Rejected"),
    ])
}

@Test("RFC 5429 coverage catalog records tested and delegated behavior")
func rfc5429CoverageCatalog() {
    for entry in RFC5429Coverage.entries { cites(entry) }
    #expect(RFC5429Coverage.entries.contains { $0.status == .deferred })
    #expect(RFC5429Coverage.entries.contains { $0.status == .notApplicable })
}

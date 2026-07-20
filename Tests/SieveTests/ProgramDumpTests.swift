import Testing
@testable import Sieve

@Test("[Implementation] Program dump renders canonical control flow")
func programDumpControlFlow() throws {
    let program = try Sieve.compile("if true { keep; } else { discard; }")
    let expected = [
        "# Diagnostic rendering of a compiled Sieve program.",
        "# This output is for debugging and is not guaranteed to compile.",
        "# Original comments, require declarations, token casing, numeric",
        "# quantifiers, and literal forms are not retained.",
        "# Encoded-character expressions appear as decoded values; control",
        "# characters are shown with ${unicode:...} notation.",
        "",
        "if true {",
        "    keep;",
        "} else {",
        "    discard;",
        "}",
    ].joined(separator: "\r\n") + "\r\n"

    #expect(program.dump() == expected)
}

@Test("[Implementation] Program dump renders tests and inferred capabilities")
func programDumpTestsAndCapabilities() throws {
    let program = try Sieve.compile(
        "require [\"fileinto\", \"envelope\"]; "
            + "if allof (envelope :domain :comparator \"i;octet\" :contains [\"from\", \"to\"] [\"x\", \"y\"], "
            + "address :localpart :matches \"From\" \"*\", exists [\"To\", \"Cc\"], "
            + "header :is \"Subject\" \"hello\", size :under 2048, not false, anyof (true, false)) "
            + "{ fileinto \"Archive\"; } elsif true { redirect \"x@example.com\"; stop; }"
    )

    let dump = program.dump()
    #expect(dump.contains("# Inferred optional capability use: envelope, fileinto.\r\n"))
    #expect(dump.contains(
        "envelope :comparator \"i;octet\" :contains :domain [\"from\", \"to\"] [\"x\", \"y\"]"
    ))
    #expect(dump.contains(
        "address :comparator \"i;ascii-casemap\" :matches :localpart \"From\" \"*\""
    ))
    #expect(dump.contains("header :comparator \"i;ascii-casemap\" :is \"Subject\" \"hello\""))
    #expect(dump.contains("size :under 2048"))
    #expect(dump.contains("anyof (true, false)"))
    #expect(dump.contains("    fileinto \"Archive\";\r\n"))
    #expect(dump.contains("} elsif true {\r\n    redirect \"x@example.com\";\r\n    stop;\r\n}"))
}

@Test("[Implementation] Program dump makes controls and quoted bytes visible")
func programDumpStringRendering() throws {
    let program = try Sieve.compile(
        #"require ["fileinto", "encoded-character"]; fileinto "A\\B\"C${unicode:0000 2028}";"#
    )

    #expect(program.dump().contains(#"fileinto "A\\B\"C${unicode:0000}${unicode:2028}";"#))
}

@Test("[Implementation] Program dump renders RFC 5429 refusal actions")
func programDumpRejectionActions() throws {
    let program = try Sieve.compile(
        "require [\"reject\", \"ereject\"]; if true { reject \"No\"; } else { ereject \"Never\"; }"
    )
    let dump = program.dump()

    #expect(dump.contains("# Inferred optional capability use: ereject, reject.\r\n"))
    #expect(dump.contains("    reject \"No\";\r\n"))
    #expect(dump.contains("    ereject \"Never\";\r\n"))
}

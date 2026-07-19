import Testing
@testable import Sieve

@Test("[Implementation] ASCII exposes named ranges and byte classifications")
func asciiRangesAndClassifications() {
    #expect(ASCII.digits == (UInt8(ascii: "0")...UInt8(ascii: "9")))
    #expect(ASCII.uppercase == (UInt8(ascii: "A")...UInt8(ascii: "Z")))
    #expect(ASCII.lowercase == (UInt8(ascii: "a")...UInt8(ascii: "z")))

    #expect(ASCII.isDigit(UInt8(ascii: "7")))
    #expect(ASCII.isUppercase(UInt8(ascii: "Q")))
    #expect(ASCII.isLowercase(UInt8(ascii: "q")))
    #expect(!ASCII.isLowercase(ASCII.leftSquareBracket))

    #expect(ASCII.lowercased(UInt8(ascii: "Q")) == UInt8(ascii: "q"))
    #expect(ASCII.uppercased(UInt8(ascii: "q")) == UInt8(ascii: "Q"))
    #expect(ASCII.lowercased(ASCII.colon) == ASCII.colon)
}

@Test("Lexer returns or suppresses comments without returning whitespace")
func commentMode() throws {
    cites(.init("2.3", "Comments are semantically equivalent to whitespace."))
    let source = "# first\r\nkeep; /* second */"
    let utf8 = source.utf8Span
    let bytes = utf8.span

    var including = Lexer(returnComments: true)
    let included = try including.lex(bytes: bytes)
    #expect(included.map(\.kind) == [.comment, .identifier, .semicolon, .comment])

    var suppressing = Lexer(returnComments: false)
    let suppressed = try suppressing.lex(bytes: bytes)
    #expect(suppressed.map(\.kind) == [.identifier, .semicolon])
    #expect(suppressed[0].range == 9..<13)
}

@Test("Lexer recognizes every RFC 5228 token class")
func tokenClasses() throws {
    cites(.init("8.1", "The lexical structure of sieve is defined in the following grammar."))
    let source = "name :tag 123K \"value\" [ ] { } ( ) , ;"
    let utf8 = source.utf8Span
    var lexer = Lexer(returnComments: false)
    let lexemes = try lexer.lex(bytes: utf8.span)
    #expect(lexemes.map(\.kind) == [
        .identifier, .tag, .number, .quotedString,
        .leftBracket, .rightBracket, .leftBrace, .rightBrace,
        .leftParenthesis, .rightParenthesis, .comma, .semicolon,
    ])
}

@Test("Bare line endings and NUL are rejected", arguments: ["keep;\n", "keep;\r", "keep;\0"])
func invalidScriptBytes(source: String) {
    cites(.init("2.1", "NUL is never permitted in scripts, while CR and LF can only appear as the CRLF line ending."))
    #expect(throws: Sieve.CompileError.self) {
        try Sieve.compile(source)
    }
}

@Test("Quoted and multiline strings compile with RFC escape behavior")
func stringForms() throws {
    cites(.init("2.4.2", "An undefined escape sequence is interpreted as if there were no backslash."))
    let quoted = try Sieve.compile("require \"fileinto\"; fileinto \"a\\q\\\\b\\\"c\";")
    #expect(try quoted.execute(message: TestMessage()) == [.fileInto(mailbox: "aq\\b\"c")])

    let multiline = try Sieve.compile(
        "require \"fileinto\"; fileinto text:\r\nfirst\r\n..second\r\n.\r\n;"
    )
    #expect(try multiline.execute(message: TestMessage()) == [
        .fileInto(mailbox: "first\r\n.second\r\n")
    ])
}

@Test("Lexical diagnostics report UTF-8 offset and one-based line and column")
func lexicalLocation() {
    cites(.init("2.2", "Newlines consist of a CRLF pair."))
    do {
        _ = try Sieve.compile("keep;\r\nkeep;\n")
        Issue.record("expected a compile error")
    } catch {
        #expect(error.category == .lexical)
        #expect(error.location == .init(utf8Offset: 12, line: 2, column: 6))
    }
}

@Test(
    "[Implementation] Tolerant mode accepts LF and Unicode line separators",
    arguments: ["\n", "\u{2028}"]
)
func tolerantLineEndings(separator: String) throws {
    let source = "# comment\(separator)if true {\(separator)keep;\(separator)}"
    let program = try Sieve.compile(source, newlineMode: .tolerateBareNewlines)
    #expect(try program.execute(message: TestMessage()) == [.keep])
}

@Test(
    "[Implementation] Tolerant line endings in strings normalize to CRLF",
    arguments: ["\n", "\u{2028}"]
)
func tolerantStringsNormalizeLineEndings(separator: String) throws {
    let quotedSource = "require \"fileinto\";\(separator)fileinto \"a\(separator)b\";"
    let quoted = try Sieve.compile(quotedSource, newlineMode: .tolerateBareNewlines)
    #expect(try quoted.execute(message: TestMessage()) == [.fileInto(mailbox: "a\r\nb")])

    let multilineSource = "require \"fileinto\";\(separator)fileinto text:\(separator)line\(separator).\(separator);"
    let multiline = try Sieve.compile(multilineSource, newlineMode: .tolerateBareNewlines)
    #expect(try multiline.execute(message: TestMessage()) == [.fileInto(mailbox: "line\r\n")])
}

@Test("[Implementation] Tolerant mode still rejects bare CR and paragraph separator")
func tolerantModeRejectsOtherSeparators() {
    for source in ["keep;\rdiscard;", "keep;\u{2029}discard;"] {
        #expect(throws: Sieve.CompileError.self) {
            try Sieve.compile(source, newlineMode: .tolerateBareNewlines)
        }
    }
}

@Test("[Implementation] Tolerant diagnostics count accepted Unicode line separators")
func tolerantDiagnosticLocation() {
    do {
        _ = try Sieve.compile("keep;\u{2028}@", newlineMode: .tolerateBareNewlines)
        Issue.record("expected a compile error")
    } catch {
        #expect(error.location == .init(utf8Offset: 8, line: 2, column: 1))
    }
}

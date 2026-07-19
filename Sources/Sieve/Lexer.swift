internal enum LexemeKind: Equatable, Sendable {
    case identifier
    case tag
    case number
    case quotedString
    case multilineString
    case leftBracket
    case rightBracket
    case leftBrace
    case rightBrace
    case leftParenthesis
    case rightParenthesis
    case comma
    case semicolon
    case comment
}

internal struct Lexeme: Equatable, Sendable {
    let kind: LexemeKind
    let range: Range<Int>
}

internal struct Lexer {
    private let returnComments: Bool
    private let newlineMode: Sieve.NewlineMode
    private var index = 0

    init(returnComments: Bool, newlineMode: Sieve.NewlineMode = .strict) {
        self.returnComments = returnComments
        self.newlineMode = newlineMode
    }

    mutating func lex(bytes: Span<UInt8>) throws(Sieve.CompileError) -> [Lexeme] {
        var result: [Lexeme] = []

        while index < bytes.count {
            let byte = bytes[index]
            switch byte {
            case 0:
                throw error("NUL is not permitted in a Sieve script", at: index, bytes: bytes)
            case 0x20, 0x09:
                index += 1
            case 0x0D:
                try consumeLineEnding(bytes: bytes)
            case 0x0A:
                if newlineMode == .tolerateBareNewlines {
                    index += 1
                } else {
                    throw error("LF must be preceded by CR", at: index, bytes: bytes)
                }
            case 0x23:
                let comment = try consumeHashComment(bytes: bytes)
                if returnComments { result.append(comment) }
            case 0x2F where peek(1, bytes: bytes) == 0x2A:
                let comment = try consumeBracketComment(bytes: bytes)
                if returnComments { result.append(comment) }
            case 0x22:
                result.append(try consumeQuotedString(bytes: bytes))
            case 0x3A:
                result.append(try consumeTag(bytes: bytes))
            case 0x30...0x39:
                result.append(try consumeNumber(bytes: bytes))
            case 0x41...0x5A, 0x61...0x7A, 0x5F:
                if startsMultilineString(bytes: bytes) {
                    result.append(try consumeMultilineString(bytes: bytes))
                } else {
                    result.append(consumeIdentifier(bytes: bytes))
                }
            case 0x5B:
                result.append(single(.leftBracket))
            case 0x5D:
                result.append(single(.rightBracket))
            case 0x7B:
                result.append(single(.leftBrace))
            case 0x7D:
                result.append(single(.rightBrace))
            case 0x28:
                result.append(single(.leftParenthesis))
            case 0x29:
                result.append(single(.rightParenthesis))
            case 0x2C:
                result.append(single(.comma))
            case 0x3B:
                result.append(single(.semicolon))
            case 0xE2 where newlineMode == .tolerateBareNewlines
                && isUnicodeLineSeparator(at: index, bytes: bytes):
                index += 3
            case 0x80...0xFF:
                throw error("non-ASCII text is only permitted in strings and comments", at: index, bytes: bytes)
            default:
                throw error("unexpected byte in Sieve script", at: index, bytes: bytes)
            }
        }
        return result
    }

    private mutating func single(_ kind: LexemeKind) -> Lexeme {
        let start = index
        index += 1
        return Lexeme(kind: kind, range: start..<index)
    }

    private mutating func consumeLineEnding(bytes: Span<UInt8>) throws(Sieve.CompileError) {
        guard let length = lineEndingLength(at: index, bytes: bytes) else {
            if bytes[index] == 0x0D {
                throw error("CR must be followed by LF", at: index, bytes: bytes)
            }
            throw error("expected a recognized line ending", at: index, bytes: bytes)
        }
        index += length
    }

    private mutating func consumeHashComment(bytes: Span<UInt8>) throws(Sieve.CompileError) -> Lexeme {
        let start = index
        index += 1
        while index < bytes.count {
            if let length = lineEndingLength(at: index, bytes: bytes) {
                index += length
                return Lexeme(kind: .comment, range: start..<index)
            }
            switch bytes[index] {
            case 0:
                throw error("NUL is not permitted in a comment", at: index, bytes: bytes)
            case 0x0D:
                throw error("CR must be followed by LF", at: index, bytes: bytes)
            case 0x0A:
                throw error("LF must be preceded by CR", at: index, bytes: bytes)
            default:
                index += 1
            }
        }
        throw error("hash comment must end with a recognized line ending", at: start, bytes: bytes)
    }

    private mutating func consumeBracketComment(bytes: Span<UInt8>) throws(Sieve.CompileError) -> Lexeme {
        let start = index
        index += 2
        while index < bytes.count {
            if let length = lineEndingLength(at: index, bytes: bytes) {
                index += length
                continue
            }
            switch bytes[index] {
            case 0:
                throw error("NUL is not permitted in a comment", at: index, bytes: bytes)
            case 0x0D:
                throw error("CR must be followed by LF", at: index, bytes: bytes)
            case 0x0A:
                throw error("LF must be preceded by CR", at: index, bytes: bytes)
            case 0x2A where peek(1, bytes: bytes) == 0x2F:
                index += 2
                return Lexeme(kind: .comment, range: start..<index)
            default:
                index += 1
            }
        }
        throw error("unterminated bracketed comment", at: start, bytes: bytes)
    }

    private mutating func consumeQuotedString(bytes: Span<UInt8>) throws(Sieve.CompileError) -> Lexeme {
        let start = index
        index += 1
        while index < bytes.count {
            if let length = lineEndingLength(at: index, bytes: bytes) {
                index += length
                continue
            }
            switch bytes[index] {
            case 0:
                throw error("NUL is not permitted in a quoted string", at: index, bytes: bytes)
            case 0x22:
                index += 1
                return Lexeme(kind: .quotedString, range: start..<index)
            case 0x5C:
                guard let next = peek(1, bytes: bytes) else {
                    throw error("unterminated quoted string", at: start, bytes: bytes)
                }
                if next == 0 || next == 0x0D || next == 0x0A
                    || (newlineMode == .tolerateBareNewlines
                        && isUnicodeLineSeparator(at: index + 1, bytes: bytes)) {
                    throw error("invalid quoted-string escape", at: index, bytes: bytes)
                }
                index += 2
            case 0x0D:
                throw error("CR must be followed by LF", at: index, bytes: bytes)
            case 0x0A:
                throw error("LF must be preceded by CR", at: index, bytes: bytes)
            default:
                index += 1
            }
        }
        throw error("unterminated quoted string", at: start, bytes: bytes)
    }

    private func startsMultilineString(bytes: Span<UInt8>) -> Bool {
        let spelling: [UInt8] = [0x74, 0x65, 0x78, 0x74, 0x3A]
        guard index + spelling.count <= bytes.count else { return false }
        for offset in spelling.indices {
            if asciiLower(bytes[index + offset]) != spelling[offset] { return false }
        }
        return true
    }

    private mutating func consumeMultilineString(bytes: Span<UInt8>) throws(Sieve.CompileError) -> Lexeme {
        let start = index
        index += 5
        while index < bytes.count, bytes[index] == 0x20 || bytes[index] == 0x09 {
            index += 1
        }
        if index < bytes.count, bytes[index] == 0x23 {
            _ = try consumeHashComment(bytes: bytes)
        } else {
            guard index < bytes.count, lineEndingLength(at: index, bytes: bytes) != nil else {
                throw error("text: must be followed by a line ending or a hash comment", at: index, bytes: bytes)
            }
            try consumeLineEnding(bytes: bytes)
        }

        while index < bytes.count {
            let lineStart = index
            while index < bytes.count, lineEndingLength(at: index, bytes: bytes) == nil {
                if bytes[index] == 0 {
                    throw error("NUL is not permitted in a multiline string", at: index, bytes: bytes)
                }
                if bytes[index] == 0x0D || bytes[index] == 0x0A {
                    break
                }
                index += 1
            }
            guard index < bytes.count, let endingLength = lineEndingLength(at: index, bytes: bytes) else {
                throw error("multiline string line has an invalid line ending", at: index, bytes: bytes)
            }
            let isTerminator = index == lineStart + 1 && bytes[lineStart] == 0x2E
            index += endingLength
            if isTerminator {
                return Lexeme(kind: .multilineString, range: start..<index)
            }
        }
        throw error("unterminated multiline string", at: start, bytes: bytes)
    }

    private mutating func consumeTag(bytes: Span<UInt8>) throws(Sieve.CompileError) -> Lexeme {
        let start = index
        index += 1
        guard index < bytes.count, isIdentifierStart(bytes[index]) else {
            throw error("a tag colon must be followed by an identifier", at: start, bytes: bytes)
        }
        index += 1
        while index < bytes.count, isIdentifierContinuation(bytes[index]) {
            index += 1
        }
        return Lexeme(kind: .tag, range: start..<index)
    }

    private mutating func consumeIdentifier(bytes: Span<UInt8>) -> Lexeme {
        let start = index
        index += 1
        while index < bytes.count, isIdentifierContinuation(bytes[index]) {
            index += 1
        }
        return Lexeme(kind: .identifier, range: start..<index)
    }

    private mutating func consumeNumber(bytes: Span<UInt8>) throws(Sieve.CompileError) -> Lexeme {
        let start = index
        while index < bytes.count, (0x30...0x39).contains(bytes[index]) {
            index += 1
        }
        if index < bytes.count, [0x4B, 0x4D, 0x47].contains(asciiUpper(bytes[index])) {
            index += 1
        }
        if index < bytes.count, isIdentifierContinuation(bytes[index]) {
            throw error("number and identifier must be separated by whitespace", at: index, bytes: bytes)
        }
        return Lexeme(kind: .number, range: start..<index)
    }

    private func peek(_ distance: Int, bytes: Span<UInt8>) -> UInt8? {
        let position = index + distance
        return position < bytes.count ? bytes[position] : nil
    }

    private func error(_ message: String, at offset: Int, bytes: Span<UInt8>) -> Sieve.CompileError {
        .init(
            category: .lexical,
            message: message,
            location: sourceLocation(at: offset, in: bytes, newlineMode: newlineMode)
        )
    }

    private func lineEndingLength(at offset: Int, bytes: Span<UInt8>) -> Int? {
        guard offset < bytes.count else { return nil }
        if bytes[offset] == 0x0D,
           offset + 1 < bytes.count,
           bytes[offset + 1] == 0x0A {
            return 2
        }
        guard newlineMode == .tolerateBareNewlines else { return nil }
        if bytes[offset] == 0x0A { return 1 }
        if isUnicodeLineSeparator(at: offset, bytes: bytes) { return 3 }
        return nil
    }
}

internal func isUnicodeLineSeparator(at offset: Int, bytes: Span<UInt8>) -> Bool {
    offset + 2 < bytes.count
        && bytes[offset] == 0xE2
        && bytes[offset + 1] == 0x80
        && bytes[offset + 2] == 0xA8
}

internal func asciiLower(_ byte: UInt8) -> UInt8 {
    (0x41...0x5A).contains(byte) ? byte + 0x20 : byte
}

internal func asciiUpper(_ byte: UInt8) -> UInt8 {
    (0x61...0x7A).contains(byte) ? byte - 0x20 : byte
}

private func isIdentifierStart(_ byte: UInt8) -> Bool {
    (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte) || byte == 0x5F
}

private func isIdentifierContinuation(_ byte: UInt8) -> Bool {
    isIdentifierStart(byte) || (0x30...0x39).contains(byte)
}

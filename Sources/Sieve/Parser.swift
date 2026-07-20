internal struct Parser {
    private let source: String
    private let lexemes: [Lexeme]
    private let newlineMode: Sieve.NewlineMode
    private var index = 0
    private var capabilities: Set<String> = []
    private let maximumDepth = 64

    init(source: String, lexemes: [Lexeme], newlineMode: Sieve.NewlineMode) {
        self.source = source
        self.lexemes = lexemes
        self.newlineMode = newlineMode
    }

    mutating func parseProgram() throws(Sieve.CompileError) -> [Command] {
        while isIdentifier("require") {
            try parseRequire()
        }

        let commands = try parseCommands(untilRightBrace: false, depth: 0)
        guard index == lexemes.count else {
            throw error(.syntax, "unexpected token after program", at: currentOffset)
        }
        return commands
    }

    private mutating func parseRequire() throws(Sieve.CompileError) {
        let start = try consumeIdentifier("require")
        let required = try parseStringList(applyEncodedCharacter: false)
        try consume(.semicolon, message: "require must end with a semicolon")

        let supported = [
            "fileinto",
            "envelope",
            "encoded-character",
            "environment",
            "reject",
            "ereject",
            "relational",
            "spamtest",
            "spamtestplus",
            "subaddress",
            "virustest",
            "comparator-i;octet",
            "comparator-i;ascii-casemap",
            "comparator-i;ascii-numeric",
        ]
        for capability in required {
            guard supported.contains(capability) else {
                throw error(
                    .capability,
                    "unsupported capability \"\(capability)\"",
                    at: start.range.lowerBound
                )
            }
            capabilities.insert(capability)
        }
    }

    private mutating func parseCommands(
        untilRightBrace: Bool,
        depth: Int
    ) throws(Sieve.CompileError) -> [Command] {
        guard depth <= maximumDepth else {
            throw error(.limit, "command nesting exceeds \(maximumDepth) levels", at: currentOffset)
        }

        var commands: [Command] = []
        while index < lexemes.count {
            if currentKind == .rightBrace {
                if untilRightBrace { return commands }
                throw error(.syntax, "unexpected closing brace", at: currentOffset)
            }
            guard currentKind == .identifier else {
                throw error(.syntax, "expected a command identifier", at: currentOffset)
            }

            if isIdentifier("require") {
                throw error(.semantic, "require must precede every non-require command", at: currentOffset)
            }
            if isIdentifier("elsif") || isIdentifier("else") {
                throw error(.semantic, "elsif or else must immediately follow an if branch", at: currentOffset)
            }

            commands.append(
                isIdentifier("if")
                    ? try parseConditional(depth: depth)
                    : try parseSimpleCommand()
            )
        }

        if untilRightBrace {
            throw error(.syntax, "unterminated command block", at: sourceUTF8Count)
        }
        return commands
    }

    private mutating func parseConditional(depth: Int) throws(Sieve.CompileError) -> Command {
        let ifToken = try consumeIdentifier("if")
        var branches: [ConditionalBranch] = []
        let firstTest = try parseTest(depth: 1)
        branches.append(.init(test: firstTest, commands: try parseBlock(depth: depth + 1)))

        while isIdentifier("elsif") {
            _ = try consumeIdentifier("elsif")
            let test = try parseTest(depth: 1)
            branches.append(.init(test: test, commands: try parseBlock(depth: depth + 1)))
        }

        var otherwise: [Command]?
        if isIdentifier("else") {
            _ = try consumeIdentifier("else")
            otherwise = try parseBlock(depth: depth + 1)
        }

        return Command(
            kind: .conditional(branches: branches, otherwise: otherwise),
            location: location(of: ifToken)
        )
    }

    private mutating func parseBlock(depth: Int) throws(Sieve.CompileError) -> [Command] {
        guard depth <= maximumDepth else {
            throw error(.limit, "command nesting exceeds \(maximumDepth) levels", at: currentOffset)
        }
        try consume(.leftBrace, message: "expected a command block")
        let commands = try parseCommands(untilRightBrace: true, depth: depth)
        try consume(.rightBrace, message: "unterminated command block")
        return commands
    }

    private mutating func parseSimpleCommand() throws(Sieve.CompileError) -> Command {
        let token = try consumeIdentifier()
        let name = normalizedText(of: token)
        let kind: Command.Kind

        switch name {
        case "stop":
            try consume(.semicolon, message: "stop takes no arguments")
            kind = .stop
        case "keep":
            try consume(.semicolon, message: "keep takes no arguments")
            kind = .action(.keep)
        case "discard":
            try consume(.semicolon, message: "discard takes no arguments")
            kind = .action(.discard)
        case "fileinto":
            try requireCapability("fileinto", at: token.range.lowerBound)
            let mailbox = try parseSingleString()
            try consume(.semicolon, message: "fileinto must end after its mailbox argument")
            kind = .action(.fileInto(mailbox))
        case "redirect":
            let address = try parseSingleString()
            guard isValidSieveAddress(address) else {
                throw error(.semantic, "redirect argument is not a valid Sieve address", at: token.range.lowerBound)
            }
            try consume(.semicolon, message: "redirect must end after its address argument")
            kind = .action(.redirect(address))
        case "reject":
            try requireCapability("reject", at: token.range.lowerBound)
            let reason = try parseSingleString()
            try consume(.semicolon, message: "reject must end after its reason argument")
            kind = .action(.reject(reason))
        case "ereject":
            try requireCapability("ereject", at: token.range.lowerBound)
            let reason = try parseSingleString()
            try consume(.semicolon, message: "ereject must end after its reason argument")
            kind = .action(.ereject(reason))
        default:
            throw error(.semantic, "unknown command \"\(text(of: token))\"", at: token.range.lowerBound)
        }

        return Command(kind: kind, location: location(of: token))
    }

    private mutating func parseTest(depth: Int) throws(Sieve.CompileError) -> TestExpression {
        guard depth <= maximumDepth else {
            throw error(.limit, "test nesting exceeds \(maximumDepth) levels", at: currentOffset)
        }
        let token = try consumeIdentifier()
        let name = normalizedText(of: token)
        let kind: TestExpression.Kind

        switch name {
        case "true":
            kind = .true
        case "false":
            kind = .false
        case "not":
            kind = .not(try parseTest(depth: depth + 1))
        case "allof":
            kind = .allOf(try parseTestList(depth: depth + 1))
        case "anyof":
            kind = .anyOf(try parseTestList(depth: depth + 1))
        case "exists":
            kind = .exists(try parseStringList())
        case "size":
            let tag = try consumeTag()
            let comparison: SizeComparison
            switch normalizedText(of: tag) {
            case ":over": comparison = .over
            case ":under": comparison = .under
            default:
                throw error(.semantic, "size requires exactly one of :over or :under", at: tag.range.lowerBound)
            }
            kind = .size(comparison: comparison, limit: try parseNumber())
        case "spamtest":
            let options = try parseMatchOptions(allowAddressPart: false, allowPercent: true)
            if options.percent {
                try requireCapability("spamtestplus", at: token.range.lowerBound)
            } else if !capabilities.contains("spamtest") && !capabilities.contains("spamtestplus") {
                throw error(
                    .capability,
                    "spamtest or spamtestplus must be enabled by require",
                    at: token.range.lowerBound
                )
            }
            kind = .spam(options: options, key: try parseSingleString())
        case "environment":
            try requireCapability("environment", at: token.range.lowerBound)
            kind = .environment(
                options: try parseMatchOptions(allowAddressPart: false),
                name: try parseSingleString(),
                keys: try parseStringList()
            )
        case "virustest":
            try requireCapability("virustest", at: token.range.lowerBound)
            kind = .virus(
                options: try parseMatchOptions(allowAddressPart: false),
                key: try parseSingleString()
            )
        case "header":
            let options = try parseMatchOptions(allowAddressPart: false)
            kind = .header(
                options: options,
                headers: try parseStringList(),
                keys: try parseStringList()
            )
        case "address":
            let options = try parseMatchOptions(allowAddressPart: true)
            kind = .address(
                options: options,
                headers: try parseStringList(),
                keys: try parseStringList()
            )
        case "envelope":
            try requireCapability("envelope", at: token.range.lowerBound)
            let options = try parseMatchOptions(allowAddressPart: true)
            let parts = try parseStringList()
            for part in parts where asciiLowercased(part) != "from" && asciiLowercased(part) != "to" {
                throw error(.semantic, "unknown envelope part \"\(part)\"", at: token.range.lowerBound)
            }
            kind = .envelope(options: options, parts: parts, keys: try parseStringList())
        default:
            throw error(.semantic, "unknown test \"\(text(of: token))\"", at: token.range.lowerBound)
        }
        return TestExpression(kind: kind, location: location(of: token))
    }

    private mutating func parseTestList(depth: Int) throws(Sieve.CompileError) -> [TestExpression] {
        guard depth <= maximumDepth else {
            throw error(.limit, "test-list nesting exceeds \(maximumDepth) levels", at: currentOffset)
        }
        try consume(.leftParenthesis, message: "expected a parenthesized test list")
        guard currentKind == .identifier else {
            throw error(.syntax, "test list must contain at least one test", at: currentOffset)
        }
        var tests = [try parseTest(depth: depth)]
        while currentKind == .comma {
            index += 1
            tests.append(try parseTest(depth: depth))
        }
        try consume(.rightParenthesis, message: "unterminated test list")
        return tests
    }

    private mutating func parseMatchOptions(
        allowAddressPart: Bool,
        allowPercent: Bool = false
    ) throws(Sieve.CompileError) -> MatchOptions {
        var result = MatchOptions()
        var sawComparator = false
        var sawMatchType = false
        var sawAddressPart = false

        while currentKind == .tag {
            let tag = try consumeTag()
            switch normalizedText(of: tag) {
            case ":comparator":
                guard !sawComparator else {
                    throw error(.semantic, ":comparator may only appear once", at: tag.range.lowerBound)
                }
                sawComparator = true
                let name = asciiLowercased(try parseSingleString())
                switch name {
                case "i;octet": result.comparator = .octet
                case "i;ascii-casemap": result.comparator = .asciiCasemap
                case "i;ascii-numeric":
                    try requireCapability("comparator-i;ascii-numeric", at: tag.range.lowerBound)
                    result.comparator = .asciiNumeric
                default:
                    throw error(.capability, "unsupported comparator \"\(name)\"", at: tag.range.lowerBound)
                }
            case ":is", ":contains", ":matches":
                guard !sawMatchType else {
                    throw error(.semantic, "match type may only be specified once", at: tag.range.lowerBound)
                }
                sawMatchType = true
                switch normalizedText(of: tag) {
                case ":contains": result.matchType = .contains
                case ":matches": result.matchType = .matches
                default: result.matchType = .is
                }
            case ":value", ":count":
                try requireCapability("relational", at: tag.range.lowerBound)
                guard !sawMatchType else {
                    throw error(.semantic, "match type may only be specified once", at: tag.range.lowerBound)
                }
                sawMatchType = true
                let spelling = asciiLowercased(try parseSingleString())
                let relationalOperator: RelationalOperator
                switch spelling {
                case "gt": relationalOperator = .greaterThan
                case "ge": relationalOperator = .greaterThanOrEqual
                case "lt": relationalOperator = .lessThan
                case "le": relationalOperator = .lessThanOrEqual
                case "eq": relationalOperator = .equal
                case "ne": relationalOperator = .notEqual
                default:
                    throw error(
                        .semantic,
                        "unknown relational operator \"\(spelling)\"",
                        at: tag.range.lowerBound
                    )
                }
                result.matchType = normalizedText(of: tag) == ":value"
                    ? .value(relationalOperator)
                    : .count(relationalOperator)
            case ":percent" where allowPercent:
                guard !result.percent else {
                    throw error(.semantic, ":percent may only appear once", at: tag.range.lowerBound)
                }
                result.percent = true
            case ":all" where allowAddressPart,
                 ":localpart" where allowAddressPart,
                 ":domain" where allowAddressPart,
                 ":user" where allowAddressPart,
                 ":detail" where allowAddressPart:
                guard !sawAddressPart else {
                    throw error(.semantic, "address part may only be specified once", at: tag.range.lowerBound)
                }
                sawAddressPart = true
                switch normalizedText(of: tag) {
                case ":localpart": result.addressPart = .localPart
                case ":domain": result.addressPart = .domain
                case ":user":
                    try requireCapability("subaddress", at: tag.range.lowerBound)
                    result.addressPart = .user
                case ":detail":
                    try requireCapability("subaddress", at: tag.range.lowerBound)
                    result.addressPart = .detail
                default: result.addressPart = .all
                }
            default:
                throw error(.semantic, "unsupported tagged argument \"\(text(of: tag))\"", at: tag.range.lowerBound)
            }
        }

        if result.comparator == .asciiNumeric {
            switch result.matchType {
            case .contains, .matches:
                throw error(
                    .semantic,
                    "i;ascii-numeric does not support substring or wildcard matching",
                    at: currentOffset
                )
            case .is, .value, .count:
                break
            }
        }
        if case .count = result.matchType, result.comparator != .asciiNumeric {
            throw error(
                .semantic,
                ":count requires the i;ascii-numeric comparator",
                at: currentOffset
            )
        }
        return result
    }

    private mutating func parseStringList(
        applyEncodedCharacter: Bool? = nil
    ) throws(Sieve.CompileError) -> [String] {
        if currentKind == .leftBracket {
            index += 1
            guard isString(currentKind) else {
                throw error(.syntax, "string list must contain at least one string", at: currentOffset)
            }
            var strings = [try parseSingleString(applyEncodedCharacter: applyEncodedCharacter)]
            while currentKind == .comma {
                index += 1
                strings.append(try parseSingleString(applyEncodedCharacter: applyEncodedCharacter))
            }
            try consume(.rightBracket, message: "unterminated string list")
            return strings
        }
        return [try parseSingleString(applyEncodedCharacter: applyEncodedCharacter)]
    }

    private mutating func parseSingleString(
        applyEncodedCharacter: Bool? = nil
    ) throws(Sieve.CompileError) -> String {
        guard isString(currentKind), let token = current else {
            throw error(.syntax, "expected a string", at: currentOffset)
        }
        index += 1
        let raw = token.kind == .quotedString
            ? decodeQuotedString(token)
            : decodeMultilineString(token)
        let shouldDecode = applyEncodedCharacter ?? capabilities.contains("encoded-character")
        return shouldDecode ? try decodeEncodedCharacters(in: raw, at: token.range.lowerBound) : raw
    }

    private mutating func parseNumber() throws(Sieve.CompileError) -> UInt64 {
        guard currentKind == .number, let token = current else {
            throw error(.syntax, "expected a number", at: currentOffset)
        }
        index += 1
        var spelling = text(of: token)
        var multiplier: UInt64 = 1
        if let suffix = spelling.last, suffix == "K" || suffix == "k" || suffix == "M" || suffix == "m" || suffix == "G" || suffix == "g" {
            spelling.removeLast()
            switch suffix {
            case "K", "k": multiplier = 1 << 10
            case "M", "m": multiplier = 1 << 20
            default: multiplier = 1 << 30
            }
        }
        guard let base = UInt64(spelling) else {
            throw error(.semantic, "number is outside the supported UInt64 range", at: token.range.lowerBound)
        }
        let (value, overflow) = base.multipliedReportingOverflow(by: multiplier)
        guard !overflow else {
            throw error(.semantic, "quantified number overflows UInt64", at: token.range.lowerBound)
        }
        return value
    }

    private mutating func requireCapability(
        _ capability: String,
        at offset: Int
    ) throws(Sieve.CompileError) {
        guard capabilities.contains(capability) else {
            throw error(.capability, "\(capability) must be enabled by require", at: offset)
        }
    }

    private func decodeQuotedString(_ token: Lexeme) -> String {
        let utf8 = source.utf8Span
        let bytes = utf8.span
        var output: [UInt8] = []
        output.reserveCapacity(max(0, token.range.count - 2))
        var cursor = token.range.lowerBound + 1
        let end = token.range.upperBound - 1
        while cursor < end {
            if bytes[cursor] == 0x5C {
                cursor += 1
                output.append(bytes[cursor])
                cursor += 1
            } else if let length = lineEndingLength(at: cursor, bytes: bytes) {
                output.append(0x0D)
                output.append(0x0A)
                cursor += length
            } else {
                output.append(bytes[cursor])
                cursor += 1
            }
        }
        return String(decoding: output, as: UTF8.self)
    }

    private func decodeMultilineString(_ token: Lexeme) -> String {
        let utf8 = source.utf8Span
        let bytes = utf8.span
        var cursor = token.range.lowerBound + 5
        while cursor < token.range.upperBound {
            if let length = lineEndingLength(at: cursor, bytes: bytes) {
                cursor += length
                break
            }
            cursor += 1
        }

        var output: [UInt8] = []
        while cursor < token.range.upperBound {
            let lineStart = cursor
            while lineEndingLength(at: cursor, bytes: bytes) == nil { cursor += 1 }
            let lineEnd = cursor
            let endingLength = lineEndingLength(at: cursor, bytes: bytes)!
            cursor += endingLength
            if lineEnd == lineStart + 1, bytes[lineStart] == 0x2E { break }
            let contentStart = lineEnd > lineStart + 1 && bytes[lineStart] == 0x2E && bytes[lineStart + 1] == 0x2E
                ? lineStart + 1
                : lineStart
            for position in contentStart..<lineEnd { output.append(bytes[position]) }
            output.append(0x0D)
            output.append(0x0A)
        }
        return String(decoding: output, as: UTF8.self)
    }

    private func decodeEncodedCharacters(
        in value: String,
        at offset: Int
    ) throws(Sieve.CompileError) -> String {
        let input = Array(value.utf8)
        var output: [UInt8] = []
        var cursor = 0

        while cursor < input.count {
            guard input[cursor] == 0x24,
                  cursor + 2 < input.count,
                  input[cursor + 1] == 0x7B,
                  let close = input[(cursor + 2)...].firstIndex(of: 0x7D)
            else {
                output.append(input[cursor])
                cursor += 1
                continue
            }

            let body = Array(input[(cursor + 2)..<close])
            if let replacement = try decodeEncodedBody(body, at: offset) {
                output.append(contentsOf: replacement)
                cursor = close + 1
            } else {
                output.append(input[cursor])
                cursor += 1
            }
        }

        guard let decoded = String(validating: output, as: UTF8.self) else {
            throw error(
                .semantic,
                "encoded-character result is not valid UTF-8",
                at: offset
            )
        }
        return decoded
    }

    private func decodeEncodedBody(
        _ body: [UInt8],
        at offset: Int
    ) throws(Sieve.CompileError) -> [UInt8]? {
        guard let colon = body.firstIndex(of: 0x3A) else { return nil }
        let name = String(decoding: body[..<colon].map(ASCII.lowercased), as: UTF8.self)
        let content = Array(body[(colon + 1)...])

        if name == "hex" {
            guard let groups = parseHexGroups(content, maximumDigits: 2) else { return nil }
            return groups.map { UInt8($0) }
        }
        if name == "unicode" {
            guard let groups = parseHexGroups(content, maximumDigits: nil) else { return nil }
            var result: [UInt8] = []
            for scalarValue in groups {
                guard scalarValue <= 0x10FFFF,
                      !(0xD800...0xDFFF).contains(scalarValue),
                      let scalar = Unicode.Scalar(scalarValue)
                else {
                    throw error(.semantic, "encoded Unicode scalar is out of range", at: offset)
                }
                result.append(contentsOf: String(scalar).utf8)
            }
            return result
        }
        return nil
    }

    private func parseHexGroups(
        _ bytes: [UInt8],
        maximumDigits: Int?
    ) -> [UInt32]? {
        var cursor = 0
        while cursor < bytes.count, isBlank(bytes[cursor]) { cursor += 1 }
        guard cursor < bytes.count else { return nil }
        var result: [UInt32] = []

        while cursor < bytes.count {
            var value: UInt32 = 0
            var digits = 0
            while cursor < bytes.count, let digit = hexValue(bytes[cursor]) {
                digits += 1
                if let maximumDigits, digits > maximumDigits { return nil }
                let (multiplied, multiplyOverflow) = value.multipliedReportingOverflow(by: 16)
                let (added, addOverflow) = multiplied.addingReportingOverflow(UInt32(digit))
                if multiplyOverflow || addOverflow { value = UInt32.max } else { value = added }
                cursor += 1
            }
            guard digits > 0 else { return nil }
            result.append(value)
            if cursor == bytes.count { break }
            guard isBlank(bytes[cursor]) else { return nil }
            while cursor < bytes.count, isBlank(bytes[cursor]) { cursor += 1 }
        }
        return result
    }

    private mutating func consumeIdentifier(_ expected: String? = nil) throws(Sieve.CompileError) -> Lexeme {
        guard currentKind == .identifier, let token = current else {
            throw error(.syntax, "expected an identifier", at: currentOffset)
        }
        if let expected, normalizedText(of: token) != expected {
            throw error(.syntax, "expected \(expected)", at: token.range.lowerBound)
        }
        index += 1
        return token
    }

    private mutating func consumeTag() throws(Sieve.CompileError) -> Lexeme {
        guard currentKind == .tag, let token = current else {
            throw error(.syntax, "expected a tagged argument", at: currentOffset)
        }
        index += 1
        return token
    }

    private mutating func consume(_ kind: LexemeKind, message: String) throws(Sieve.CompileError) {
        guard currentKind == kind else {
            throw error(.syntax, message, at: currentOffset)
        }
        index += 1
    }

    private var current: Lexeme? {
        index < lexemes.count ? lexemes[index] : nil
    }

    private var currentKind: LexemeKind? { current?.kind }
    private var currentOffset: Int { current?.range.lowerBound ?? sourceUTF8Count }
    private var sourceUTF8Count: Int {
        let utf8 = source.utf8Span
        return utf8.count
    }

    private func isIdentifier(_ expected: String) -> Bool {
        guard let current, current.kind == .identifier else { return false }
        return normalizedText(of: current) == expected
    }

    private func isString(_ kind: LexemeKind?) -> Bool {
        kind == .quotedString || kind == .multilineString
    }

    private func text(of token: Lexeme) -> String {
        let utf8 = source.utf8Span
        let bytes = utf8.span
        var contents: [UInt8] = []
        contents.reserveCapacity(token.range.count)
        for offset in token.range { contents.append(bytes[offset]) }
        return String(decoding: contents, as: UTF8.self)
    }

    private func normalizedText(of token: Lexeme) -> String {
        asciiLowercased(text(of: token))
    }

    private func location(of token: Lexeme) -> Sieve.SourceLocation {
        let utf8 = source.utf8Span
        let bytes = utf8.span
        return sourceLocation(
            at: token.range.lowerBound,
            in: bytes,
            newlineMode: newlineMode
        )
    }

    private func error(
        _ category: Sieve.CompileError.Category,
        _ message: String,
        at offset: Int
    ) -> Sieve.CompileError {
        let utf8 = source.utf8Span
        let bytes = utf8.span
        return .init(
            category: category,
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

internal func asciiLowercased(_ value: String) -> String {
    String(decoding: value.utf8.map(ASCII.lowercased), as: UTF8.self)
}

private func isBlank(_ byte: UInt8) -> Bool {
    byte == 0x20 || byte == 0x09 || byte == 0x0D || byte == 0x0A
}

private func hexValue(_ byte: UInt8) -> UInt8? {
    switch byte {
    case 0x30...0x39: byte - 0x30
    case 0x41...0x46: byte - 0x41 + 10
    case 0x61...0x66: byte - 0x61 + 10
    default: nil
    }
}

private func isValidSieveAddress(_ value: String) -> Bool {
    let trimmed = trimASCIIWhitespace(value)
    let candidate: String
    if let opening = trimmed.lastIndex(of: "<"), trimmed.last == ">" {
        let phrase = trimASCIIWhitespace(String(trimmed[..<opening]))
        guard !phrase.isEmpty,
              !phrase.contains("<"),
              !phrase.contains(">")
        else { return false }
        candidate = String(trimmed[trimmed.index(after: opening)..<trimmed.index(before: trimmed.endIndex)])
    } else {
        guard !trimmed.contains("<"), !trimmed.contains(">") else { return false }
        candidate = trimmed
    }

    let bytes = Array(candidate.utf8)
    var separator: Int?
    var quoted = false
    var escaped = false
    var domainLiteral = false
    for index in bytes.indices {
        let byte = bytes[index]
        if escaped {
            escaped = false
        } else if quoted {
            if byte == 0x5C { escaped = true }
            else if byte == 0x22 { quoted = false }
        } else if domainLiteral {
            if byte == 0x5C { escaped = true }
            else if byte == 0x5D { domainLiteral = false }
        } else {
            switch byte {
            case 0x22 where index == 0:
                quoted = true
            case 0x5B:
                domainLiteral = true
            case 0x40:
                guard separator == nil else { return false }
                separator = index
            case 0x20, 0x09, 0x0D, 0x0A, 0x3A, 0x2C:
                return false
            default:
                break
            }
        }
    }

    guard !quoted, !escaped, !domainLiteral,
          let separator,
          separator > 0,
          separator + 1 < bytes.count
    else { return false }

    return isValidLocalPart(Array(bytes[..<separator]))
        && isValidDomain(Array(bytes[(separator + 1)...]))
}

private func isValidLocalPart(_ bytes: [UInt8]) -> Bool {
    if bytes.first == 0x22 {
        guard bytes.count >= 2, bytes.last == 0x22 else { return false }
        var escaped = false
        for byte in bytes.dropFirst().dropLast() {
            if escaped {
                guard byte != 0 && byte != 0x0D && byte != 0x0A else { return false }
                escaped = false
            } else if byte == 0x5C {
                escaped = true
            } else if byte == 0 || byte == 0x0D || byte == 0x0A || byte == 0x22 {
                return false
            }
        }
        return !escaped
    }
    return isDotAtom(bytes, allowed: isAText)
}

private func isValidDomain(_ bytes: [UInt8]) -> Bool {
    if bytes.first == 0x5B {
        guard bytes.count >= 2, bytes.last == 0x5D else { return false }
        var escaped = false
        for byte in bytes.dropFirst().dropLast() {
            if escaped {
                guard byte != 0 && byte != 0x0D && byte != 0x0A else { return false }
                escaped = false
            } else if byte == 0x5C {
                escaped = true
            } else if byte == 0 || byte == 0x0D || byte == 0x0A || byte == 0x5B || byte == 0x5D {
                return false
            }
        }
        return !escaped
    }
    return isDotAtom(bytes, allowed: isAText)
}

private func isDotAtom(_ bytes: [UInt8], allowed: (UInt8) -> Bool) -> Bool {
    guard !bytes.isEmpty, bytes.first != 0x2E, bytes.last != 0x2E else { return false }
    var previousWasDot = false
    for byte in bytes {
        if byte == 0x2E {
            if previousWasDot { return false }
            previousWasDot = true
        } else {
            guard allowed(byte) else { return false }
            previousWasDot = false
        }
    }
    return true
}

private func isAText(_ byte: UInt8) -> Bool {
    (0x41...0x5A).contains(byte)
        || (0x61...0x7A).contains(byte)
        || (0x30...0x39).contains(byte)
        || [0x21, 0x23, 0x24, 0x25, 0x26, 0x27, 0x2A, 0x2B, 0x2D,
            0x2F, 0x3D, 0x3F, 0x5E, 0x5F, 0x60, 0x7B, 0x7C, 0x7D, 0x7E].contains(byte)
}

internal func trimASCIIWhitespace(_ value: String) -> String {
    let bytes = Array(value.utf8)
    var start = 0
    var end = bytes.count
    while start < end, bytes[start] == 0x20 || bytes[start] == 0x09 { start += 1 }
    while end > start, bytes[end - 1] == 0x20 || bytes[end - 1] == 0x09 { end -= 1 }
    return String(decoding: bytes[start..<end], as: UTF8.self)
}

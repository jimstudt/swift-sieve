internal struct Executor<M: Sieve.Message> {
    private let message: M
    private let environment: (any Sieve.Environment)?
    private let limits: Sieve.ExecutionLimits
    private var actions: [Sieve.Action] = []
    private var redirectCount: UInt = 0
    private var rejectionCount: UInt = 0

    init(
        message: M,
        environment: (any Sieve.Environment)?,
        limits: Sieve.ExecutionLimits
    ) {
        self.message = message
        self.environment = environment
        self.limits = limits
    }

    mutating func execute(_ commands: [Command]) throws(Sieve.ExecutionError) -> [Sieve.Action] {
        _ = try executeCommands(commands)
        if actions.isEmpty {
            let location = commands.first?.location ?? .init(utf8Offset: 0, line: 1, column: 1)
            try append(.keep, at: location)
        }
        return actions
    }

    private mutating func executeCommands(
        _ commands: [Command]
    ) throws(Sieve.ExecutionError) -> Bool {
        for command in commands {
            switch command.kind {
            case .stop:
                return true
            case .action(let action):
                try executeAction(action, at: command.location)
            case .conditional(let branches, let otherwise):
                var selected: [Command]?
                for branch in branches {
                    if try evaluate(branch.test) {
                        selected = branch.commands
                        break
                    }
                }
                if selected == nil { selected = otherwise }
                if let selected, try executeCommands(selected) { return true }
            }
        }
        return false
    }

    private mutating func executeAction(
        _ action: ActionCommand,
        at location: Sieve.SourceLocation
    ) throws(Sieve.ExecutionError) {
        switch action {
        case .keep:
            try append(.keep, at: location)
        case .fileInto(let mailbox):
            try append(.fileInto(mailbox: mailbox), at: location)
        case .redirect(let address):
            guard redirectCount < limits.maximumRedirects else {
                throw error("redirect limit of \(limits.maximumRedirects) exceeded", at: location)
            }
            try append(.redirect(address: address), at: location)
            redirectCount += 1
        case .discard:
            try append(.discard, at: location)
        case .reject(let reason):
            try executeRejection(.reject(reason: reason), at: location)
        case .ereject(let reason):
            guard message.supportsProtocolLevelRejection else {
                throw error(
                    "ereject requires an execution environment that supports protocol-level rejection",
                    category: .semantic,
                    at: location
                )
            }
            try executeRejection(.ereject(reason: reason), at: location)
        }
    }

    private mutating func executeRejection(
        _ action: Sieve.Action,
        at location: Sieve.SourceLocation
    ) throws(Sieve.ExecutionError) {
        guard rejectionCount == 0 else {
            throw error(
                "a Sieve execution may perform at most one reject or ereject action",
                category: .semantic,
                at: location
            )
        }
        try append(action, at: location)
        rejectionCount += 1
    }

    private mutating func append(
        _ action: Sieve.Action,
        at location: Sieve.SourceLocation
    ) throws(Sieve.ExecutionError) {
        switch action {
        case .keep where actions.contains(.keep):
            return
        case .fileInto(let mailbox) where actions.contains(.fileInto(mailbox: mailbox)):
            return
        default:
            break
        }

        guard UInt(actions.count) < limits.maximumActions else {
            throw error("action limit of \(limits.maximumActions) exceeded", at: location)
        }
        actions.append(action)
    }

    private func evaluate(_ expression: TestExpression) throws(Sieve.ExecutionError) -> Bool {
        switch expression.kind {
        case .true:
            return true
        case .false:
            return false
        case .not(let child):
            return try !evaluate(child)
        case .allOf(let tests):
            for test in tests where try !evaluate(test) { return false }
            return true
        case .anyOf(let tests):
            for test in tests where try evaluate(test) { return true }
            return false
        case .exists(let names):
            return names.allSatisfy { isValidHeaderName($0) && !message.headerValues(for: $0).isEmpty }
        case .size(let comparison, let limit):
            return comparison == .over ? message.size > limit : message.size < limit
        case .environment(let options, let name, let keys):
            return evaluateEnvironment(options: options, name: name, keys: keys)
        case .spam(let options, let key):
            return try evaluateSpam(options: options, key: key, at: expression.location)
        case .virus(let options, let key):
            return try evaluateVirus(options: options, key: key, at: expression.location)
        case .header(let options, let headers, let keys):
            if case .count = options.matchType {
                let count = headers.reduce(into: 0) { count, header in
                    guard isValidHeaderName(header) else { return }
                    count += message.headerValues(for: header).count
                }
                return countMatches(count, keys: keys, options: options)
            }
            return headers.contains { header in
                guard isValidHeaderName(header) else { return false }
                return message.headerValues(for: header).contains { value in
                    keys.contains { matches(trimASCIIWhitespace(value), key: $0, options: options) }
                }
            }
        case .address(let options, let headers, let keys):
            if case .count = options.matchType {
                let count = headers.reduce(into: 0) { count, header in
                    guard isValidHeaderName(header) else { return }
                    count += message.addresses(inHeaderNamed: header)?.count ?? 0
                }
                return countMatches(count, keys: keys, options: options)
            }
            return headers.contains { header in
                guard isValidHeaderName(header), let addresses = message.addresses(inHeaderNamed: header) else {
                    return false
                }
                return addresses.contains { address in
                    guard let value = addressValue(address, part: options.addressPart) else {
                        return false
                    }
                    return keys.contains { matches(value, key: $0, options: options) }
                }
            }
        case .envelope(let options, let parts, let keys):
            if case .count = options.matchType {
                let count = parts.reduce(into: 0) { count, part in
                    if case .address? = message.envelopeAddress(for: asciiLowercased(part)) {
                        count += 1
                    }
                }
                return countMatches(count, keys: keys, options: options)
            }
            return parts.contains { part in
                guard let address = message.envelopeAddress(for: asciiLowercased(part)) else { return false }
                let value: String?
                switch address {
                case .nullReversePath:
                    value = ""
                case .address(let parsed):
                    value = addressValue(parsed, part: options.addressPart)
                }
                guard let value else { return false }
                return keys.contains { matches(value, key: $0, options: options) }
            }
        }
    }

    private func evaluateEnvironment(
        options: MatchOptions,
        name: String,
        keys: [String]
    ) -> Bool {
        guard let value = environmentValue(named: name) else { return false }
        let comparedValue = if case .count = options.matchType {
            value.isEmpty ? "0" : "1"
        } else {
            value
        }
        return keys.contains { matches(comparedValue, key: $0, options: options) }
    }

    private func environmentValue(named item: String) -> String? {
        guard let environment else { return nil }
        return switch item {
        case "domain": environment.domain
        case "host": environment.host
        case "location": environment.location?.rawValue
        case "name": environment.name
        case "phase": environment.phase?.rawValue
        case "remote-host": environment.remoteHost
        case "remote-ip": environment.remoteIP
        case "version": environment.version
        default:
            item.hasPrefix("vnd.") ? environment.vendorExtension(item) : nil
        }
    }

    private func evaluateSpam(
        options: MatchOptions,
        key: String,
        at location: Sieve.SourceLocation
    ) throws(Sieve.ExecutionError) -> Bool {
        let spamScore = message.spamScore
        guard spamScore <= 10 else {
            throw error("message spam score must be in the range 0...10", category: .semantic, at: location)
        }
        var normalized = spamScore
        if options.percent {
            let spamPercentage = message.spamPercentage
            guard spamPercentage <= 100 else {
                throw error(
                    "message spam percentage must be in the range 0...100",
                    category: .semantic,
                    at: location
                )
            }
            guard spamScore != 0 || spamPercentage == 0 else {
                throw error(
                    "a nonzero spam percentage requires a tested spam score",
                    category: .semantic,
                    at: location
                )
            }
            normalized = spamPercentage
        }

        return statusMatches(
            normalized: String(normalized),
            wasTested: spamScore != 0,
            key: key,
            options: options
        )
    }

    private func evaluateVirus(
        options: MatchOptions,
        key: String,
        at location: Sieve.SourceLocation
    ) throws(Sieve.ExecutionError) -> Bool {
        let virusScore = message.virusScore
        guard virusScore <= 5 else {
            throw error("message virus score must be in the range 0...5", category: .semantic, at: location)
        }
        return statusMatches(
            normalized: String(virusScore),
            wasTested: virusScore != 0,
            key: key,
            options: options
        )
    }

    private func statusMatches(
        normalized: String,
        wasTested: Bool,
        key: String,
        options: MatchOptions
    ) -> Bool {
        let value = if case .count = options.matchType {
            wasTested ? "1" : "0"
        } else {
            normalized
        }
        return matches(value, key: key, options: options)
    }

    private func countMatches(_ count: Int, keys: [String], options: MatchOptions) -> Bool {
        let value = String(count)
        return keys.contains { matches(value, key: $0, options: options) }
    }

    private func addressValue(_ address: Sieve.Address, part: AddressPart) -> String? {
        switch part {
        case .all: address.value
        case .localPart: address.localPart
        case .domain: address.domain
        case .user: address.subaddress?.user ?? address.localPart
        case .detail: address.subaddress?.detail
        }
    }

    private func error(
        _ message: String,
        category: Sieve.ExecutionError.Category = .limit,
        at location: Sieve.SourceLocation
    ) -> Sieve.ExecutionError {
        .init(category: category, message: message, location: location)
    }
}

private func matches(_ value: String, key: String, options: MatchOptions) -> Bool {
    var valueBytes = Array(value.utf8)
    var keyBytes = Array(key.utf8)
    if options.comparator == .asciiCasemap {
        valueBytes = valueBytes.map(ASCII.lowercased)
        keyBytes = keyBytes.map(ASCII.lowercased)
    }

    switch options.matchType {
    case .is:
        return compare(valueBytes, keyBytes, using: options.comparator) == .equal
    case .contains:
        guard options.comparator != .asciiNumeric else { return false }
        return contains(valueBytes, keyBytes)
    case .matches:
        guard options.comparator != .asciiNumeric else { return false }
        return wildcardMatches(valueBytes, pattern: keyBytes)
    case .value(let relationalOperator), .count(let relationalOperator):
        return relationalOperator.accepts(compare(valueBytes, keyBytes, using: options.comparator))
    }
}

private enum CollationOrder: Equatable {
    case less
    case equal
    case greater
}

private extension RelationalOperator {
    func accepts(_ order: CollationOrder) -> Bool {
        switch self {
        case .greaterThan: order == .greater
        case .greaterThanOrEqual: order == .greater || order == .equal
        case .lessThan: order == .less
        case .lessThanOrEqual: order == .less || order == .equal
        case .equal: order == .equal
        case .notEqual: order != .equal
        }
    }
}

private func compare(
    _ left: [UInt8],
    _ right: [UInt8],
    using comparator: Comparator
) -> CollationOrder {
    switch comparator {
    case .octet, .asciiCasemap:
        lexicographicOrder(left, right)
    case .asciiNumeric:
        numericOrder(left, right)
    }
}

private func lexicographicOrder(_ left: [UInt8], _ right: [UInt8]) -> CollationOrder {
    lexicographicOrder(left[...], right[...])
}

private func lexicographicOrder(
    _ left: ArraySlice<UInt8>,
    _ right: ArraySlice<UInt8>
) -> CollationOrder {
    for (leftByte, rightByte) in zip(left, right) {
        if leftByte < rightByte { return .less }
        if leftByte > rightByte { return .greater }
    }
    if left.count < right.count { return .less }
    if left.count > right.count { return .greater }
    return .equal
}

private func numericOrder(_ left: [UInt8], _ right: [UInt8]) -> CollationOrder {
    let leftDigits = significantNumericPrefix(left)
    let rightDigits = significantNumericPrefix(right)

    switch (leftDigits, rightDigits) {
    case (nil, nil):
        return .equal
    case (nil, _):
        return .greater
    case (_, nil):
        return .less
    case (.some(let leftDigits), .some(let rightDigits)):
        if leftDigits.count < rightDigits.count { return .less }
        if leftDigits.count > rightDigits.count { return .greater }
        return lexicographicOrder(leftDigits, rightDigits)
    }
}

private func significantNumericPrefix(_ bytes: [UInt8]) -> ArraySlice<UInt8>? {
    guard let first = bytes.first, ASCII.isDigit(first) else { return nil }
    let end = bytes.firstIndex(where: { !ASCII.isDigit($0) }) ?? bytes.endIndex
    var start = bytes.startIndex
    while start + 1 < end, bytes[start] == ASCII.digitZero { start += 1 }
    return bytes[start..<end]
}

private func contains(_ value: [UInt8], _ key: [UInt8]) -> Bool {
    if key.isEmpty { return true }
    guard key.count <= value.count else { return false }
    for start in 0...(value.count - key.count) {
        var equal = true
        for offset in key.indices where value[start + offset] != key[offset] {
            equal = false
            break
        }
        if equal { return true }
    }
    return false
}

private enum WildcardToken {
    case literal(UInt8)
    case anyOne
    case anySequence
}

private func wildcardMatches(_ value: [UInt8], pattern: [UInt8]) -> Bool {
    var tokens: [WildcardToken] = []
    var cursor = 0
    while cursor < pattern.count {
        if pattern[cursor] == 0x5C,
           cursor + 1 < pattern.count,
           pattern[cursor + 1] == 0x2A || pattern[cursor + 1] == 0x3F {
            tokens.append(.literal(pattern[cursor + 1]))
            cursor += 2
        } else if pattern[cursor] == 0x2A {
            if case .anySequence? = tokens.last {
                // Adjacent stars are equivalent to one star.
            } else {
                tokens.append(.anySequence)
            }
            cursor += 1
        } else if pattern[cursor] == 0x3F {
            tokens.append(.anyOne)
            cursor += 1
        } else {
            tokens.append(.literal(pattern[cursor]))
            cursor += 1
        }
    }

    var valueIndex = 0
    var tokenIndex = 0
    var starIndex: Int?
    var starValueIndex = 0

    while valueIndex < value.count {
        if tokenIndex < tokens.count {
            switch tokens[tokenIndex] {
            case .literal(let byte) where byte == value[valueIndex]:
                valueIndex += 1
                tokenIndex += 1
                continue
            case .anyOne:
                valueIndex += 1
                tokenIndex += 1
                continue
            case .anySequence:
                starIndex = tokenIndex
                starValueIndex = valueIndex
                tokenIndex += 1
                continue
            default:
                break
            }
        }

        if let starIndex {
            starValueIndex += 1
            valueIndex = starValueIndex
            tokenIndex = starIndex + 1
        } else {
            return false
        }
    }

    while tokenIndex < tokens.count {
        guard case .anySequence = tokens[tokenIndex] else { return false }
        tokenIndex += 1
    }
    return true
}

private func isValidHeaderName(_ value: String) -> Bool {
    let bytes = Array(value.utf8)
    guard !bytes.isEmpty else { return false }
    return bytes.allSatisfy { (0x21...0x7E).contains($0) && $0 != 0x3A }
}

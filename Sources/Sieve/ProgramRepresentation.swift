internal struct Command: Sendable {
    let kind: Kind
    let location: Sieve.SourceLocation

    enum Kind: Sendable {
        case conditional(branches: [ConditionalBranch], otherwise: [Command]?)
        case stop
        case action(ActionCommand)
    }
}

internal struct ConditionalBranch: Sendable {
    let test: TestExpression
    let commands: [Command]
}

internal enum ActionCommand: Sendable {
    case keep
    case fileInto(String)
    case redirect(String)
    case discard
    case reject(String)
    case ereject(String)
}

internal struct TestExpression: Sendable {
    let kind: Kind
    let location: Sieve.SourceLocation

    indirect enum Kind: Sendable {
        case address(options: MatchOptions, headers: [String], keys: [String])
        case allOf([TestExpression])
        case anyOf([TestExpression])
        case envelope(options: MatchOptions, parts: [String], keys: [String])
        case environment(options: MatchOptions, name: String, keys: [String])
        case exists([String])
        case `false`
        case header(options: MatchOptions, headers: [String], keys: [String])
        case not(TestExpression)
        case size(comparison: SizeComparison, limit: UInt64)
        case spam(options: MatchOptions, key: String)
        case `true`
        case virus(options: MatchOptions, key: String)
    }
}

internal struct MatchOptions: Sendable {
    var comparator: Comparator = .asciiCasemap
    var matchType: MatchType = .is
    var addressPart: AddressPart = .all
    var percent = false
}

internal enum Comparator: Equatable, Sendable {
    case octet
    case asciiCasemap
    case asciiNumeric
}

internal enum MatchType: Equatable, Sendable {
    case `is`
    case contains
    case matches
    case value(RelationalOperator)
    case count(RelationalOperator)
}

internal enum RelationalOperator: Equatable, Sendable {
    case greaterThan
    case greaterThanOrEqual
    case lessThan
    case lessThanOrEqual
    case equal
    case notEqual
}

internal enum AddressPart: Equatable, Sendable {
    case all
    case localPart
    case domain
    case user
    case detail
}

internal enum SizeComparison: Equatable, Sendable {
    case over
    case under
}

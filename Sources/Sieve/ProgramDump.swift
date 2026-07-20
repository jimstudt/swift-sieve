extension Sieve.Program {
    /// Returns a source-like diagnostic rendering of this compiled program.
    ///
    /// The rendering is intended for debugging, not recompilation. Compilation
    /// discards comments, `require` declarations, original token casing,
    /// numeric quantifiers, and literal spelling. The returned text begins with
    /// comments explaining those limitations and identifying optional
    /// capabilities that can still be inferred from the lowered program.
    ///
    /// Control characters in strings are made visible with RFC 5228
    /// `encoded-character` notation.
    ///
    /// - Returns: A deterministic Sieve source-like representation using CRLF
    ///   line endings.
    public func dump() -> String {
        ProgramDumper(commands: commands).render()
    }
}

private struct ProgramDumper {
    let commands: [Command]

    func render() -> String {
        var lines = [
            "# Diagnostic rendering of a compiled Sieve program.",
            "# This output is for debugging and is not guaranteed to compile.",
            "# Original comments, require declarations, token casing, numeric",
            "# quantifiers, and literal forms are not retained.",
            "# Encoded-character expressions appear as decoded values; control",
            "# characters are shown with ${unicode:...} notation.",
        ]

        let capabilities = inferredCapabilities(in: commands)
        if !capabilities.isEmpty {
            lines.append("# Inferred optional capability use: \(capabilities.joined(separator: ", ")).")
            lines.append("# Add appropriate require declarations before adapting this text.")
        }

        if !commands.isEmpty {
            lines.append("")
            lines.append(contentsOf: renderCommands(commands, depth: 0))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    private func renderCommands(_ commands: [Command], depth: Int) -> [String] {
        commands.flatMap { renderCommand($0, depth: depth) }
    }

    private func renderCommand(_ command: Command, depth: Int) -> [String] {
        let indentation = String(repeating: "    ", count: depth)
        switch command.kind {
        case .stop:
            return ["\(indentation)stop;"]
        case .action(let action):
            return ["\(indentation)\(renderAction(action));"]
        case .conditional(let branches, let otherwise):
            guard let first = branches.first else {
                return ["\(indentation)# Unable to render an invalid conditional with no branches."]
            }

            var lines = ["\(indentation)if \(renderTest(first.test)) {"]
            lines.append(contentsOf: renderCommands(first.commands, depth: depth + 1))

            for branch in branches.dropFirst() {
                lines.append("\(indentation)} elsif \(renderTest(branch.test)) {")
                lines.append(contentsOf: renderCommands(branch.commands, depth: depth + 1))
            }

            if let otherwise {
                lines.append("\(indentation)} else {")
                lines.append(contentsOf: renderCommands(otherwise, depth: depth + 1))
            }
            lines.append("\(indentation)}")
            return lines
        }
    }

    private func renderAction(_ action: ActionCommand) -> String {
        switch action {
        case .keep:
            "keep"
        case .fileInto(let mailbox):
            "fileinto \(renderString(mailbox))"
        case .redirect(let address):
            "redirect \(renderString(address))"
        case .discard:
            "discard"
        case .reject(let reason):
            "reject \(renderString(reason))"
        case .ereject(let reason):
            "ereject \(renderString(reason))"
        }
    }

    private func renderTest(_ expression: TestExpression) -> String {
        switch expression.kind {
        case .true:
            "true"
        case .false:
            "false"
        case .not(let test):
            "not \(renderTest(test))"
        case .allOf(let tests):
            "allof (\(renderTestList(tests)))"
        case .anyOf(let tests):
            "anyof (\(renderTestList(tests)))"
        case .exists(let headers):
            "exists \(renderStringList(headers))"
        case .size(let comparison, let limit):
            "size \(comparison == .over ? ":over" : ":under") \(limit)"
        case .environment(let options, let name, let keys):
            "environment \(renderOptions(options, includeAddressPart: false)) "
                + "\(renderString(name)) \(renderStringList(keys))"
        case .spam(let options, let key):
            "spamtest \(renderOptions(options, includeAddressPart: false)) \(renderString(key))"
        case .virus(let options, let key):
            "virustest \(renderOptions(options, includeAddressPart: false)) \(renderString(key))"
        case .header(let options, let headers, let keys):
            "header \(renderOptions(options, includeAddressPart: false)) "
                + "\(renderStringList(headers)) \(renderStringList(keys))"
        case .address(let options, let headers, let keys):
            "address \(renderOptions(options, includeAddressPart: true)) "
                + "\(renderStringList(headers)) \(renderStringList(keys))"
        case .envelope(let options, let parts, let keys):
            "envelope \(renderOptions(options, includeAddressPart: true)) "
                + "\(renderStringList(parts)) \(renderStringList(keys))"
        }
    }

    private func renderTestList(_ tests: [TestExpression]) -> String {
        tests.map(renderTest).joined(separator: ", ")
    }

    private func renderOptions(_ options: MatchOptions, includeAddressPart: Bool) -> String {
        let comparator: String
        switch options.comparator {
        case .octet: comparator = "i;octet"
        case .asciiCasemap: comparator = "i;ascii-casemap"
        case .asciiNumeric: comparator = "i;ascii-numeric"
        }

        let matchType: String
        switch options.matchType {
        case .is: matchType = ":is"
        case .contains: matchType = ":contains"
        case .matches: matchType = ":matches"
        case .value(let relationalOperator):
            matchType = ":value \(renderString(render(relationalOperator)))"
        case .count(let relationalOperator):
            matchType = ":count \(renderString(render(relationalOperator)))"
        }

        var rendered = options.percent ? ":percent " : ""
        rendered += ":comparator \(renderString(comparator)) \(matchType)"
        if includeAddressPart {
            switch options.addressPart {
            case .all: rendered += " :all"
            case .localPart: rendered += " :localpart"
            case .domain: rendered += " :domain"
            case .user: rendered += " :user"
            case .detail: rendered += " :detail"
            }
        }
        return rendered
    }

    private func render(_ relationalOperator: RelationalOperator) -> String {
        switch relationalOperator {
        case .greaterThan: "gt"
        case .greaterThanOrEqual: "ge"
        case .lessThan: "lt"
        case .lessThanOrEqual: "le"
        case .equal: "eq"
        case .notEqual: "ne"
        }
    }

    private func renderStringList(_ values: [String]) -> String {
        guard values.count != 1 else { return renderString(values[0]) }
        return "[\(values.map(renderString).joined(separator: ", "))]"
    }

    private func renderString(_ value: String) -> String {
        var rendered = "\""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case UInt32(ASCII.doubleQuote):
                rendered += "\\\""
            case UInt32(ASCII.backslash):
                rendered += "\\\\"
            case 0x00...0x1F, 0x7F...0x9F, 0x2028, 0x2029:
                let hexadecimal = String(scalar.value, radix: 16, uppercase: true)
                let padding = String(repeating: "0", count: max(0, 4 - hexadecimal.count))
                rendered += "${unicode:\(padding)\(hexadecimal)}"
            default:
                rendered.unicodeScalars.append(scalar)
            }
        }
        rendered += "\""
        return rendered
    }

    private func inferredCapabilities(in commands: [Command]) -> [String] {
        var capabilities: Set<String> = []
        inspect(commands, capabilities: &capabilities)
        return capabilities.sorted()
    }

    private func inspect(_ commands: [Command], capabilities: inout Set<String>) {
        for command in commands {
            switch command.kind {
            case .stop:
                break
            case .action(.fileInto):
                capabilities.insert("fileinto")
            case .action(.reject):
                capabilities.insert("reject")
            case .action(.ereject):
                capabilities.insert("ereject")
            case .action:
                break
            case .conditional(let branches, let otherwise):
                for branch in branches {
                    inspect(branch.test, capabilities: &capabilities)
                    inspect(branch.commands, capabilities: &capabilities)
                }
                if let otherwise { inspect(otherwise, capabilities: &capabilities) }
            }
        }
    }

    private func inspect(_ expression: TestExpression, capabilities: inout Set<String>) {
        switch expression.kind {
        case .envelope(let options, _, _):
            capabilities.insert("envelope")
            inspect(options, capabilities: &capabilities)
        case .environment(let options, _, _):
            capabilities.insert("environment")
            inspect(options, capabilities: &capabilities)
        case .address(let options, _, _), .header(let options, _, _):
            inspect(options, capabilities: &capabilities)
        case .spam(let options, _):
            if options.percent {
                capabilities.remove("spamtest")
                capabilities.insert("spamtestplus")
            } else if !capabilities.contains("spamtestplus") {
                capabilities.insert("spamtest")
            }
            inspect(options, capabilities: &capabilities)
        case .virus(let options, _):
            capabilities.insert("virustest")
            inspect(options, capabilities: &capabilities)
        case .allOf(let tests), .anyOf(let tests):
            for test in tests { inspect(test, capabilities: &capabilities) }
        case .not(let test):
            inspect(test, capabilities: &capabilities)
        case .exists, .false, .size, .true:
            break
        }
    }

    private func inspect(_ options: MatchOptions, capabilities: inout Set<String>) {
        switch options.addressPart {
        case .user, .detail:
            capabilities.insert("subaddress")
        case .all, .localPart, .domain:
            break
        }
        if options.comparator == .asciiNumeric {
            capabilities.insert("comparator-i;ascii-numeric")
        }
        switch options.matchType {
        case .value, .count:
            capabilities.insert("relational")
        case .is, .contains, .matches:
            break
        }
    }
}

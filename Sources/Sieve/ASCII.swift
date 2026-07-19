internal enum ASCII {
    static let nul = UInt8(ascii: "\0")
    static let horizontalTab = UInt8(ascii: "\t")
    static let lineFeed = UInt8(ascii: "\n")
    static let carriageReturn = UInt8(ascii: "\r")
    static let space = UInt8(ascii: " ")

    static let doubleQuote = UInt8(ascii: "\"")
    static let numberSign = UInt8(ascii: "#")
    static let leftParenthesis = UInt8(ascii: "(")
    static let rightParenthesis = UInt8(ascii: ")")
    static let asterisk = UInt8(ascii: "*")
    static let comma = UInt8(ascii: ",")
    static let period = UInt8(ascii: ".")
    static let slash = UInt8(ascii: "/")
    static let colon = UInt8(ascii: ":")
    static let semicolon = UInt8(ascii: ";")
    static let leftSquareBracket = UInt8(ascii: "[")
    static let backslash = UInt8(ascii: "\\")
    static let rightSquareBracket = UInt8(ascii: "]")
    static let underscore = UInt8(ascii: "_")
    static let leftBrace = UInt8(ascii: "{")
    static let rightBrace = UInt8(ascii: "}")

    static let digitZero = UInt8(ascii: "0")
    static let digitNine = UInt8(ascii: "9")
    static let uppercaseA = UInt8(ascii: "A")
    static let uppercaseZ = UInt8(ascii: "Z")
    static let lowercaseA = UInt8(ascii: "a")
    static let lowercaseZ = UInt8(ascii: "z")

    static let digits = digitZero...digitNine
    static let uppercase = uppercaseA...uppercaseZ
    static let lowercase = lowercaseA...lowercaseZ

    @inline(__always)
    static func isDigit(_ byte: UInt8) -> Bool {
        digits.contains(byte)
    }

    @inline(__always)
    static func isUppercase(_ byte: UInt8) -> Bool {
        uppercase.contains(byte)
    }

    @inline(__always)
    static func isLowercase(_ byte: UInt8) -> Bool {
        lowercase.contains(byte)
    }

    @inline(__always)
    static func lowercased(_ byte: UInt8) -> UInt8 {
        isUppercase(byte) ? byte + (lowercaseA - uppercaseA) : byte
    }

    @inline(__always)
    static func uppercased(_ byte: UInt8) -> UInt8 {
        isLowercase(byte) ? byte - (lowercaseA - uppercaseA) : byte
    }
}

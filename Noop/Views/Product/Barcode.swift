import Foundation

/// Retail barcodes: 8 to 14 digits ending with a check digit.
enum Barcode {
    /// The codes to look up, the best one first. Nil when the digits are not a valid barcode.
    /// A UPC-E code is a short form: its check digit is the one of the 12 digits it stands for.
    static func candidates(_ raw: String, isUPCE: Bool = false) -> [String]? {
        let code = raw.filter { !$0.isWhitespace }
        guard (8...14).contains(code.count), code.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        if code.count == 8, isUPCE || !hasValidCheckDigit(code),
           let long = expanded(code), hasValidCheckDigit(long) {
            return [long, code]
        }
        return !isUPCE && hasValidCheckDigit(code) ? [code] : nil
    }

    private static func hasValidCheckDigit(_ code: String) -> Bool {
        let digits = code.compactMap(\.wholeNumberValue)
        // From the right: the check digit counts once, the one before it three times, and so on.
        let sum = digits.reversed().enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 1 : 3) }
        return sum % 10 == 0
    }

    private static func expanded(_ code: String) -> String? {
        let digits = code.map(String.init)
        guard digits.count == 8, digits[0] == "0" || digits[0] == "1" else { return nil }
        let d = Array(digits[1...6])
        let body = switch d[5] {
        case "0", "1", "2": d[0] + d[1] + d[5] + "0000" + d[2] + d[3] + d[4]
        case "3": d[0] + d[1] + d[2] + "00000" + d[3] + d[4]
        case "4": d[0] + d[1] + d[2] + d[3] + "00000" + d[4]
        default: d[0] + d[1] + d[2] + d[3] + d[4] + "0000" + d[5]
        }
        return digits[0] + body + digits[7]
    }
}

import Foundation

/// Does arithmetic for the model, which is weak at it. A parser of its own and nothing else: the text comes from the model,
/// so it must not reach anything that could run it.
enum Calculator {
    static let maxLength = 200
    /// Of brackets and signs, because each one is a call.
    private static let maxDepth = 30

    /// The result as text, such as "408" or "155 minutes (2 h 35 min)".
    static func result(of text: String) throws -> String {
        guard text.unicodeScalars.count <= maxLength else { throw problem("the calculation is too long") }
        if let minutes = try minutesBetweenTimes(in: text) { return "\(minutes) minutes (\(minutes / 60) h \(minutes % 60) min)" }
        var parser = Parser(text: Array(text.unicodeScalars))
        let value = try parser.sum(0).value
        guard parser.isAtEnd else { throw unreadable }
        return shown(try checked(value))
    }

    private static func problem(_ why: String) -> MacActionError { .notAllowed(why) }
    private static let unreadable = problem("only numbers, + - * / % and brackets can be calculated, or one time minus another, such as 17:10 - 14:35")

    private static func checked(_ value: Decimal) throws -> Decimal {
        guard value.isFinite, abs(value) < Decimal(sign: .plus, exponent: 30, significand: 1) else { throw problem("the result is too large") }
        return value
    }

    private static func shown(_ value: Decimal) -> String {
        var value = value, rounded = Decimal()
        NSDecimalRound(&rounded, &value, 10, .plain)
        // A very small result is not nothing.
        return rounded == 0 ? value.description : rounded.description
    }

    /// "17:10 - 14:35". An end before the start is on the next day.
    private static func minutesBetweenTimes(in text: String) throws -> Int? {
        guard text.contains(":") else { return nil }
        guard let match = text.wholeMatch(of: #/\s*(\d{1,2}):(\d\d)\s*[-–−]\s*(\d{1,2}):(\d\d)\s*/#),
              let endHour = Int(match.1), let endMinute = Int(match.2), let startHour = Int(match.3), let startMinute = Int(match.4),
              endHour < 24, startHour < 24, endMinute < 60, startMinute < 60 else { throw unreadable }
        return ((endHour - startHour) * 60 + endMinute - startMinute + 24 * 60) % (24 * 60)
    }

    private struct Parser {
        /// `isPercent` is kept because "80 - 15%" means 15% of 80, as on a pocket calculator.
        typealias Part = (value: Decimal, isPercent: Bool)

        let text: [Unicode.Scalar]
        private var next = 0

        init(text: [Unicode.Scalar]) { self.text = text }

        private mutating func skipSpaces() { while next < text.count, text[next].properties.isWhitespace { next += 1 } }

        var isAtEnd: Bool {
            mutating get {
                skipSpaces()
                return next == text.count
            }
        }

        private mutating func take(_ choices: String) -> Bool {
            skipSpaces()
            guard next < text.count, choices.unicodeScalars.contains(text[next]) else { return false }
            next += 1
            return true
        }

        mutating func sum(_ depth: Int) throws -> Part {
            var left = try product(depth)
            while true {
                let isPlus = take("+")
                guard isPlus || take("-–−") else { return left }
                let right = try product(depth)
                let amount = try checked(right.isPercent ? left.value * right.value : right.value)
                left = (try checked(isPlus ? left.value + amount : left.value - amount), false)
            }
        }

        private mutating func product(_ depth: Int) throws -> Part {
            var left = try factor(depth)
            while true {
                if take("*×·") {
                    left = (try checked(left.value * (try factor(depth)).value), false)
                } else if take("/÷") {
                    let right = try factor(depth).value
                    guard right != 0 else { throw problem("a division by zero") }
                    left = (try checked(left.value / right), false)
                } else { return left }
            }
        }

        private mutating func factor(_ depth: Int) throws -> Part {
            guard depth < maxDepth else { throw problem("the calculation has too many brackets") }
            if take("-–−") {
                let part = try factor(depth + 1)
                return (-part.value, part.isPercent)
            }
            var value: Decimal
            if take("(") {
                value = try sum(depth + 1).value
                guard take(")") else { throw unreadable }
            } else { value = try number() }
            guard take("%") else { return (value, false) }
            value /= 100
            return (value, true)
        }

        /// Digits with one point, or with commas between groups of three. "1,5" could mean two things, so it is refused.
        private mutating func number() throws -> Decimal {
            skipSpaces()
            let start = next
            while next < text.count, ("0"..."9").contains(text[next]) || text[next] == "." || text[next] == "," { next += 1 }
            let digits = String(String.UnicodeScalarView(text[start..<next]))
            guard digits.wholeMatch(of: #/(\d+|\d{1,3}(,\d{3})+)(\.\d+)?/#) != nil, digits.count <= 25,
                  let value = Decimal(string: digits.replacing(",", with: ""), locale: Locale(identifier: "en_US_POSIX")) else { throw unreadable }
            return value
        }
    }
}

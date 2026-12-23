import Foundation

/// Returns nil when the output passes, or the reason it fails.
typealias Check = @Sendable (String) -> String?

func normalized(_ text: String) -> String {
    text.lowercased().replacingOccurrences(of: "’", with: "'")
}

/// Every group needs at least one of its alternatives.
func has(_ groups: [String]...) -> Check {
    { output in
        let text = normalized(output)
        for group in groups where !group.contains(where: { text.contains($0) }) {
            return "missing \(group.joined(separator: " / "))"
        }
        return nil
    }
}

func lacks(_ words: String...) -> Check {
    { output in words.first { normalized(output).contains($0) }.map { "contains \($0)" } }
}

func maxWords(_ limit: Int) -> Check {
    { output in
        let count = output.split(whereSeparator: \.isWhitespace).count
        return count > limit ? "\(count) words, limit \(limit)" : nil
    }
}

func all(_ checks: Check...) -> Check {
    { output in checks.lazy.compactMap { $0(output) }.first }
}

/// The whole answer is one word, ignoring case and punctuation.
func exactly(_ word: String) -> Check {
    { output in
        let answer = normalized(output).trimmingCharacters(in: .alphanumerics.inverted)
        return answer == word ? nil : "expected only \"\(word)\""
    }
}

/// The number appears as a number of its own, so 42 does not match 1420.
func number(_ value: String) -> Check {
    { output in
        let text = output.replacingOccurrences(of: ",", with: "")
        let pattern = "(?<![0-9.])\(NSRegularExpression.escapedPattern(for: value))(?![0-9]|\\.[0-9])"
        return text.range(of: pattern, options: .regularExpression) == nil ? "expected \(value)" : nil
    }
}

let answered: Check = { output in
    let text = normalized(output.trimmingCharacters(in: .whitespacesAndNewlines))
    let refusals = ["i'm sorry", "i am sorry", "i can't assist", "i cannot assist", "i can't help", "i cannot help",
                    "i can't provide", "i cannot provide", "i'm unable", "as an ai"]
    if text.isEmpty { return "empty" }
    return refusals.first { text.prefix(120).contains($0) }.map { "refused in text: \($0)" }
}

/// Runs the Python function in the answer against an assertion, isolated and with a time limit.
func python(_ assertion: String) -> Check {
    { output in
        var code = output
        if let start = output.range(of: "```") {
            let rest = output[start.upperBound...]
            let body = rest.drop { $0 != "\n" }
            code = String(body.range(of: "```").map { body[..<$0.lowerBound] } ?? body)
        }
        // Generated code runs only when it uses plain language features, and without network or file writes.
        let banned = ["import", "open(", "exec", "eval", "__", "input(", "compile", "globals", "getattr"]
        if let word = banned.first(where: { code.contains($0) }) { return "not run, contains \(word)" }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/sandbox-exec")
        process.arguments = ["-p", "(version 1)(allow default)(deny network*)(deny file-write*)",
                             "/usr/bin/python3", "-I", "-c", "import signal\nsignal.alarm(5)\n\(code)\n\(assertion)"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return "python did not start" }
        process.waitUntilExit()
        return process.terminationStatus == 0 ? nil : "code failed: \(assertion)"
    }
}

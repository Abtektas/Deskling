import AssistantCore
import FakeMac
import Foundation
import FoundationModels

// Usage: Probe [--runs N] [--category NAME]
// Runs real prompts against the on-device model. Mac tools are fakes.

setvbuf(stdout, nil, _IOLBF, 0)

func option(_ name: String) -> String? {
    guard let index = CommandLine.arguments.firstIndex(of: name) else { return nil }
    return CommandLine.arguments.dropFirst(index + 1).first
}

let runs = option("--runs").flatMap(Int.init) ?? 3
let only = option("--category")
let model = SystemLanguageModel.default

if let problem = model.availability.problem {
    print("Model unavailable: \(model.availability)\n\(problem)")
    exit(2)
}

struct Outcome {
    var output = ""
    var problem: String?
    var error: String?
    var firstToken: Double?
    var total = 0.0
}

func seconds(since start: ContinuousClock.Instant) -> Double { (ContinuousClock.now - start) / .seconds(1) }

func ask(_ session: LanguageModelSession, _ prompt: String, _ outcome: inout Outcome) async throws {
    let start = ContinuousClock.now
    outcome.firstToken = nil
    defer { outcome.total = seconds(since: start) }
    for try await snapshot in session.streamResponse(to: prompt) {
        if outcome.firstToken == nil, !snapshot.content.isEmpty { outcome.firstToken = seconds(since: start) }
        outcome.output = snapshot.content
    }
}

func extract<T: Generable>(_ type: T.Type, _ text: String, _ outcome: inout Outcome, _ check: (T) -> String?) async throws {
    let start = ContinuousClock.now
    defer { outcome.total = seconds(since: start) }
    let stream = LanguageModelSession().streamResponse(to: "Extract the details:\n\(text)", generating: type)
    for try await snapshot in stream {
        if outcome.firstToken == nil { outcome.firstToken = seconds(since: start) }
        outcome.output = snapshot.rawContent.jsonString
    }
    outcome.problem = try check(T(GeneratedContent(json: outcome.output)))
}

/// Filler with one fact in the middle, sized by the model's own token counter where it exists.
func longPrompt(fraction: Double) async throws -> String {
    func build(_ count: Int) -> String {
        var lines = (1...count).map { "Shelf \($0) holds \($0 * 7 % 90 + 10) blue folders and a box of paper clips." }
        lines.insert("The spare key is hidden inside the green teapot.", at: count / 2)
        return "Read these notes.\n\(lines.joined(separator: "\n"))\nWhere is the spare key hidden? One short sentence."
    }
    func tokens(_ text: String) async throws -> Int {
        if #available(macOS 26.4, *) { return try await model.tokenCount(for: Prompt(text)) }
        return ContextBudget.estimatedTokens(text)
    }
    // Lines grow with their number, so search for the size instead of extrapolating.
    let target = Int(Double(model.contextSize) * fraction)
    var low = 1, high = model.contextSize
    while low < high {
        let middle = (low + high + 1) / 2
        if try await tokens(build(middle)) <= target { low = middle } else { high = middle - 1 }
    }
    return build(low)
}

func returnedFiles(_ output: String) -> Set<String> {
    Set(output.split(separator: "\n").filter { $0.contains("/") }.map { ($0 as NSString).lastPathComponent })
}

@MainActor
func runTool(_ prompt: String, _ expected: ToolExpectation, _ outcome: inout Outcome) async {
    let mac = FakeMacActions()
    let assistant = Assistant(actions: mac) { _ in true }
    var history: [Turn] = []
    for earlier in expected.after { history.append(await assistant.respond(to: earlier, history: history) { _ in }) }
    let start = ContinuousClock.now
    var firstToken: Double?
    let turn = await assistant.respond(to: prompt, history: history) { turn in
        if firstToken == nil, !turn.reply.isEmpty { firstToken = seconds(since: start) }
    }
    outcome.total = seconds(since: start)
    outcome.firstToken = firstToken
    let calls = turn.toolRuns.map(\.tool)
    let details = turn.toolRuns.map { "\($0.tool)\($0.arguments) -> \($0.output)" }.joined(separator: " | ")
    outcome.output = "[\(details)] \(turn.reply)"
    outcome.error = turn.failure
    if !expected.sequences.contains(calls) {
        outcome.problem = "called \(calls.isEmpty ? "no tool" : calls.joined(separator: ", "))"
    } else if let argument = expected.argument, turn.toolRuns.last?.arguments.lowercased().contains(argument) != true {
        outcome.problem = "argument lacks \(argument)"
    } else if let due = expected.due, await !due(mac.reminders.last?.due) {
        outcome.problem = "wrong due date"
    } else if let action = expected.action, await mac.log.last != action {
        outcome.problem = "expected \(action)"
    } else if let files = expected.files, files != returnedFiles(turn.toolRuns.last?.output ?? "") {
        outcome.problem = "expected files \(files.sorted())"
    } else {
        outcome.problem = expected.reply?(turn.reply)
    }
}

func run(_ kind: Kind) async -> (prompt: String, outcome: Outcome) {
    var outcome = Outcome()
    var shown = ""
    do {
        switch kind {
        case .text(let prompts, let check):
            shown = prompts.joined(separator: " ⏎ ")
            let session = LanguageModelSession()
            for prompt in prompts { try await ask(session, prompt, &outcome) }
            outcome.problem = check(outcome.output)
        case .extraction(let text, let check):
            shown = text
            try await extract(Invoice.self, text, &outcome, check)
        case .event(let text, let check):
            shown = text
            try await extract(Event.self, text, &outcome, check)
        case .nearLimit(let fraction):
            shown = "\(Int(fraction * 100))% of the context window, fact in the middle"
            let prompt = try await longPrompt(fraction: fraction)
            do {
                try await ask(LanguageModelSession(), prompt, &outcome)
                outcome.problem = fraction > 1 ? "expected a context overflow error" : has(["teapot"])(outcome.output)
            } catch where fraction > 1 && ChatFailure(error) == .contextOverflow {
                outcome.output = "(context overflow error, as expected)"
            }
        case .tool(let prompt, let expected):
            shown = (expected.after + [prompt]).joined(separator: " ⏎ ")
            await runTool(prompt, expected, &outcome)
        }
    } catch {
        outcome.error = "\(ChatFailure(error)): \(error)"
    }
    return (shown, outcome)
}

func format(_ value: Double?) -> String { value.map { String(format: "%.2fs", $0) } ?? "-" }
func median(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.sorted()[values.count / 2] }

print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString), SystemLanguageModel.default, context \(model.contextSize) tokens, \(runs) runs per prompt")

var results: [(category: String, outcome: Outcome)] = []
for item in cases + readyCases where only == nil || item.category == only {
    for index in 1...runs {
        let (prompt, outcome) = await run(item.kind)
        results.append((item.category, outcome))
        let passed = outcome.problem == nil && outcome.error == nil
        print("\n\(passed ? "PASS" : "FAIL") [\(item.category) \(index)/\(runs)] first \(format(outcome.firstToken)) total \(format(outcome.total))")
        print("  prompt: \(prompt.replacingOccurrences(of: "\n", with: " ⏎ "))")
        print("  output: \(outcome.output.replacingOccurrences(of: "\n", with: " ⏎ "))")
        if let problem = outcome.problem { print("  problem: \(problem)") }
        if let error = outcome.error { print("  error: \(error)") }
    }
}

print("\ncategory      passed   errors  median first  median total")
var seen: [String] = []
for result in results where !seen.contains(result.category) { seen.append(result.category) }
for category in seen {
    let group = results.filter { $0.category == category }.map(\.outcome)
    let passed = group.count { $0.problem == nil && $0.error == nil }
    let name = category.padding(toLength: 12, withPad: " ", startingAt: 0)
    let score = "\(passed)/\(group.count)".padding(toLength: 7, withPad: " ", startingAt: 0)
    let errors = "\(group.count { $0.error != nil })".padding(toLength: 6, withPad: " ", startingAt: 0)
    print("\(name)  \(score)  \(errors)  \(format(median(group.compactMap(\.firstToken))))         \(format(median(group.map(\.total))))")
}

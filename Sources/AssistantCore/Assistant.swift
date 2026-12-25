import Foundation
import FoundationModels

/// Answers one prompt at a time. Every turn gets a new session built from the recent turns, so the
/// date is current and there is a single path for new, reopened and overflowing conversations.
@MainActor
public final class Assistant {
    private let model = SystemLanguageModel.default
    private let actions: any MacActions
    private let confirm: ToolExecutor.Confirm

    public init(actions: any MacActions, confirm: @escaping ToolExecutor.Confirm) {
        self.actions = actions
        self.confirm = confirm
    }

    public static func instructions(now: Date = .now) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE yyyy-MM-dd HH:mm"
        // No "you are an assistant" line: with one, the model answers ordinary questions by introducing itself.
        return """
            Answer the user's questions and chat with them in their language. \
            Use a tool only to act on this Mac, read its state or calculate. \
            Report only what the tool returned. Now: \(formatter.string(from: now)).
            """
    }

    /// Streams the turn through `update` and returns its final state. It never throws: a failure is
    /// recorded in the turn along with any partial reply and the tools that ran.
    public func respond(
        to prompt: String, history: [Turn], waiting: @escaping ToolExecutor.Waiting = { _ in }, update: @escaping @MainActor (Turn) -> Void
    ) async -> Turn {
        let state = TurnState(Turn(prompt: prompt), update)
        // Newer Macs have a larger window, but a full one delays the first word by 10 seconds or more.
        let window = min(model.contextSize, ContextBudget.baselineWindow)
        let budget = ContextBudget.historyTokens(contextSize: window, prompt: prompt)
        do {
            do {
                try await stream(prompt, history: ContextBudget.recentTurns(history, within: budget), waiting: waiting, into: state)
            } catch where ChatFailure(error) == .contextOverflow {
                state.turn.reply = ""
                let recent = ContextBudget.recentTurns(history, within: budget / 3)
                if state.turn.toolRuns.isEmpty {
                    try await stream(prompt, history: recent, waiting: waiting, into: state)
                } else {
                    // The tools already ran. Hand over their results instead of running them again.
                    let results = state.turn.toolRuns.map { "\($0.tool): \($0.output)" }.joined(separator: "\n")
                    try await stream("\(prompt)\n\nResults:\n\(ContextBudget.truncated(results))",
                                     history: recent, useTools: false, waiting: waiting, into: state)
                }
            }
        } catch {
            state.turn.failure = (Task.isCancelled ? .cancelled : ChatFailure(error)).message
        }
        return state.turn
    }

    private func stream(_ prompt: String, history: [Turn], useTools: Bool = true,
                        waiting: @escaping ToolExecutor.Waiting, into state: TurnState) async throws {
        // Only a list that the model still sees.
        let listed = history.flatMap(\.toolRuns).last { $0.files != nil }?.files ?? []
        let executor = ToolExecutor(actions: actions, confirm: confirm, record: { run in await state.add(run) },
                                    waiting: waiting, listed: listed)
        let tools = useTools ? executor.tools : []
        let session = LanguageModelSession(
            model: model, tools: tools,
            transcript: Self.transcript(history, tools: tools, instructions: Self.instructions()))
        for try await snapshot in session.streamResponse(to: prompt) {
            state.turn.reply = snapshot.content
        }
        try Task.checkCancellation()
    }

    static func transcript(_ history: [Turn], tools: [any Tool], instructions: String) -> Transcript {
        func text(_ content: String) -> [Transcript.Segment] { [.text(.init(content: content))] }
        var entries: [Transcript.Entry] = [
            .instructions(.init(segments: text(instructions), toolDefinitions: tools.map { .init(tool: $0) }))
        ]
        for turn in history {
            entries.append(.prompt(.init(segments: text(turn.prompt))))
            for run in turn.toolRuns {
                guard let arguments = try? GeneratedContent(json: run.arguments) else { continue }
                let id = run.id.uuidString
                entries.append(.toolCalls(.init([.init(id: id, toolName: run.tool, arguments: arguments)])))
                entries.append(.toolOutput(.init(id: id, toolName: run.tool, segments: text(run.output))))
            }
            if !turn.reply.isEmpty {
                entries.append(.response(.init(assetIDs: [], segments: text(turn.reply))))
            }
        }
        return Transcript(entries: entries)
    }
}

@MainActor
private final class TurnState {
    var turn: Turn { didSet { update(turn) } }
    private let update: @MainActor (Turn) -> Void

    init(_ turn: Turn, _ update: @escaping @MainActor (Turn) -> Void) {
        self.turn = turn
        self.update = update
    }

    func add(_ run: ToolRun) { turn.toolRuns.append(run) }
}

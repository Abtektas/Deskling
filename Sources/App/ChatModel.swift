import AssistantCore
import Foundation
import Observation

@MainActor @Observable
final class ChatModel {
    private(set) var conversations: [Conversation]
    var selection: Conversation.ID?
    private(set) var respondingIn: Conversation.ID?
    var storageError: String?
    let confirmations = ConfirmationQueue()

    @ObservationIgnored private let store = ConversationStore.standard
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private lazy var assistant = Assistant(actions: SystemMacActions()) { [confirmations] in
        await confirmations.ask($0)
    }

    init() {
        conversations = store.load()
        if conversations.isEmpty { newConversation() } else { selection = conversations[0].id }
    }

    var selected: Conversation? { conversations.first { $0.id == selection } }

    /// Reuses an empty conversation. An empty one is never written to disk.
    func newConversation() {
        if let empty = conversations.first(where: \.turns.isEmpty) { selection = empty.id; return }
        let conversation = Conversation()
        conversations.insert(conversation, at: 0)
        selection = conversation.id
    }

    func delete(_ id: Conversation.ID) {
        if respondingIn == id { stop() }
        do { try store.delete(id) } catch { storageError = error.localizedDescription; return }
        conversations.removeAll { $0.id == id }
        if selection == id { selection = conversations.first?.id }
        if conversations.isEmpty { newConversation() }
    }

    func send(_ text: String) {
        let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard respondingIn == nil, !prompt.isEmpty, let conversation = selected else { return }
        let id = conversation.id
        respondingIn = id
        change(id) { $0.turns.append(Turn(prompt: prompt)); $0.updatedAt = .now }
        save(id)
        task = Task {
            let turn = await assistant.respond(to: prompt, history: conversation.turns) { turn in
                self.change(id) { $0.turns[$0.turns.count - 1] = turn }
            }
            change(id) { $0.turns[$0.turns.count - 1] = turn; $0.updatedAt = .now }
            save(id)
            respondingIn = nil
        }
    }

    func stop() { task?.cancel() }

    /// Does nothing when the conversation was deleted while its reply was still arriving.
    private func change(_ id: Conversation.ID, _ body: (inout Conversation) -> Void) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        body(&conversations[index])
    }

    private func save(_ id: Conversation.ID) {
        guard let conversation = conversations.first(where: { $0.id == id }) else { return }
        do { try store.save(conversation) } catch { storageError = error.localizedDescription }
    }
}

import AssistantCore
import Foundation
import Observation

/// A row in the sidebar.
enum SidebarItem: Hashable {
    case brief, conversation(Conversation.ID)
}

@MainActor @Observable
final class ChatModel {
    private(set) var conversations: [Conversation]
    /// Nil only until the window opens for the first time.
    var selection: SidebarItem?
    private(set) var respondingIn: Conversation.ID?
    /// True while macOS takes long to answer a tool of the current reply.
    private(set) var isWaitingForMac = false
    /// Asks the chat to focus the message field. Picking a conversation in the sidebar keeps the focus there.
    var wantsTyping = true
    var storageError: String?
    let confirmations = ConfirmationQueue()

    @ObservationIgnored private let store: ConversationStore
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Identifies the current reply. A stopped one may still be stuck behind a permission dialog.
    @ObservationIgnored private var replyID: UUID?
    @ObservationIgnored private lazy var assistant = Assistant(actions: SystemMacActions()) { [confirmations] in
        await confirmations.ask($0)
    }

    init(store: ConversationStore = .standard, respondingIn: Conversation.ID? = nil) {
        self.store = store
        self.respondingIn = respondingIn
        conversations = store.load()
        if conversations.isEmpty { conversations = [Conversation()] }
    }

    var selected: Conversation? { conversations.first { .conversation($0.id) == selection } }

    /// Reuses an empty conversation. An empty one is never written to disk.
    func newConversation() {
        wantsTyping = true
        if let empty = conversations.first(where: \.turns.isEmpty) { selection = .conversation(empty.id); return }
        let conversation = Conversation()
        conversations.insert(conversation, at: 0)
        selection = .conversation(conversation.id)
    }

    func delete(_ id: Conversation.ID) {
        if respondingIn == id { stop() }
        do { try store.delete(id) } catch { storageError = error.localizedDescription; return }
        conversations.removeAll { $0.id == id }
        if selection == .conversation(id) { selection = conversations.first.map { .conversation($0.id) } }
        if conversations.isEmpty { newConversation() }
    }

    func rename(_ id: Conversation.ID, to name: String) {
        change(id) { $0.rename(to: name) }
        save(id)
    }

    func send(_ text: String) {
        let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard respondingIn == nil, !prompt.isEmpty, let conversation = selected else { return }
        let id = conversation.id
        respondingIn = id
        let replyID = UUID()
        self.replyID = replyID
        change(id) { $0.turns.append(Turn(prompt: prompt)); $0.updatedAt = .now }
        save(id)
        task = Task {
            let turn = await assistant.respond(to: prompt, history: conversation.turns, waiting: {
                await self.setWaiting($0, for: replyID)
            }) { turn in
                self.change(id) { $0.turns[$0.turns.count - 1] = turn }
            }
            change(id) { $0.turns[$0.turns.count - 1] = turn; $0.updatedAt = .now }
            save(id)
            respondingIn = nil
            self.replyID = nil
            isWaitingForMac = false
        }
    }

    private func setWaiting(_ isWaiting: Bool, for id: UUID) {
        if id == replyID { isWaitingForMac = isWaiting }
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

import AssistantCore
import SwiftUI

struct SidebarView: View {
    @Bindable var model: ChatModel
    var focus: FocusState<Bool>.Binding
    @State private var search = ""
    @State private var deleting: Conversation.ID?
    @State private var renaming: Conversation.ID?
    @State private var newTitle = ""

    var body: some View {
        let found = model.conversations.filter { $0.matches(search) }
        List(selection: $model.selection) {
            Button { model.newConversation() } label: {
                Label("New chat", systemImage: "square.and.pencil").frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain).selectionDisabled()
            Label("Morning Brief", systemImage: "sun.max").tag(SidebarItem.brief)
            ForEach(ConversationAge.grouped(found, now: .now), id: \.age) { group in
                Section(group.age.title) { ForEach(group.conversations, content: row) }
            }
        }
        .overlay { if found.isEmpty { ContentUnavailableView.search(text: search) } }
        .searchable(text: $search, placement: .sidebar, prompt: Text("Search conversations"))
        .focused(focus)
        .onDeleteCommand { deleting = model.selected?.id }
        .confirmationDialog("Delete this conversation?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
                            presenting: deleting) { id in
            Button("Delete", role: .destructive) { model.delete(id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This can't be undone.")
        }
        .alert("Rename conversation", isPresented: Binding { renaming != nil } set: { if !$0 { renaming = nil } }, presenting: renaming) { id in
            TextField("Name", text: $newTitle)
            Button("Rename") { model.rename(id, to: newTitle) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Leave the name empty to use the first message.")
        }
    }

    private func row(_ conversation: Conversation) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let title = conversation.title { Text(verbatim: title).lineLimit(1) } else { Text("New Conversation") }
            Text(conversation.updatedAt, format: ConversationAge(of: conversation.updatedAt, now: .now) <= .yesterday
                 ? .dateTime.hour().minute() : .dateTime.day().month())
                .scaledFont(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .help(Text(verbatim: conversation.title ?? ""))
        .contextMenu {
            Button("Rename…") {
                newTitle = conversation.title ?? ""
                renaming = conversation.id
            }
            .disabled(conversation.turns.isEmpty)
            Button("Delete", role: .destructive) { deleting = conversation.id }
        }
        .tag(SidebarItem.conversation(conversation.id))
    }
}

private extension ConversationAge {
    var title: LocalizedStringKey {
        switch self {
        case .today: "Today"
        case .yesterday: "Yesterday"
        case .lastWeek: "Previous 7 days"
        case .older: "Older"
        }
    }
}

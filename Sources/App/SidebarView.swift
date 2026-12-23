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
            ForEach(ConversationAge.grouped(found, now: .now), id: \.age) { group in
                Section(group.age.title) { ForEach(group.conversations, content: row) }
            }
        }
        .overlay { if found.isEmpty { ContentUnavailableView.search(text: search) } }
        .searchable(text: $search, placement: .sidebar, prompt: Text("Search conversations"))
        .focused(focus)
        .onDeleteCommand { deleting = model.selection }
        .confirmationDialog("Delete this conversation?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }) {
            Button("Delete", role: .destructive) {
                if let deleting { model.delete(deleting) }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text("This can't be undone.")
        }
        .alert("Rename conversation", isPresented: Binding { renaming != nil } set: { if !$0 { renaming = nil } }) {
            TextField("Name", text: $newTitle)
            Button("Rename") {
                if let renaming { model.rename(renaming, to: newTitle) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        } message: {
            Text("Leave the name empty to use the first message.")
        }
    }

    private func row(_ conversation: Conversation) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let title = conversation.title { Text(verbatim: title).lineLimit(1) } else { Text("New Conversation") }
            Text(conversation.updatedAt, format: ConversationAge(of: conversation.updatedAt, now: .now) <= .yesterday
                 ? .dateTime.hour().minute() : .dateTime.day().month())
                .font(.caption).foregroundStyle(.secondary)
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
        .tag(conversation.id)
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

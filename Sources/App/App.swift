import AssistantCore
import FoundationModels
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let brief = BriefRunner()

    /// The daily brief needs the app to run, so then closing the windows does not quit it.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !brief.schedule.isOn }
}

@main
struct AssistantApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = ChatModel()
    private var brief: BriefRunner { delegate.brief }

    var body: some Scene {
        Window(Text(verbatim: appName), id: "main") {
            ContentView(model: model, brief: brief)
        }
        .defaultSize(width: 860, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Conversation") { model.newConversation() }.keyboardShortcut("n")
            }
        }
        Window("Morning Brief", id: "brief") {
            BriefView(runner: brief)
        }
        .defaultSize(width: 720, height: 900)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}

struct ContentView: View {
    @Bindable var model: ChatModel
    let brief: BriefRunner
    @Environment(\.openWindow) private var openWindow
    @FocusState private var isSidebarFocused: Bool

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model, focus: $isSidebarFocused)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230)
        } detail: {
            if let conversation = model.selected {
                ChatView(model: model, conversation: conversation, sidebarFocus: $isSidebarFocused).id(conversation.id)
            }
        }
        .onAppear { brief.openWindow = { openWindow(id: "brief") } }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Morning Brief", systemImage: "sun.horizon") { openWindow(id: "brief") }.help("Morning Brief")
                Button("New Conversation", systemImage: "square.and.pencil") { model.newConversation() }.help("New Conversation")
            }
        }
        .frame(minWidth: 620, minHeight: 420)
        .alert("Couldn't save or delete the conversation", isPresented: .constant(model.storageError != nil)) {
            Button("OK") { model.storageError = nil }
        } message: {
            Text(verbatim: model.storageError ?? "")
        }
    }
}

struct ChatView: View {
    let model: ChatModel
    let conversation: Conversation
    var sidebarFocus: FocusState<Bool>.Binding
    @FocusState private var typing: Bool
    @State private var draft = ""
    @State private var insertion: TextSelection?

    private var problem: String? { SystemLanguageModel.default.availability.problem }

    var body: some View {
        VStack(spacing: 0) {
            if conversation.turns.isEmpty {
                ScrollView { ReadyPromptsView(pick: pick).padding() }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        ForEach(conversation.turns) { turn in
                            TurnView(turn: turn, responding: model.respondingIn == conversation.id
                                     && turn.id == conversation.turns.last?.id, waiting: model.isWaitingForMac)
                        }
                    }
                    .padding()
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
                .defaultScrollAnchor(.bottom)
            }

            if model.respondingIn == conversation.id, let request = model.confirmations.current,
               let id = model.confirmations.currentID {
                ConfirmationView(request: request) { model.confirmations.answer($0, for: id) }.id(id)
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").padding(8)
            }
            if ReadyPrompt.isMissingText(draft) {
                Text("Paste or type your text below the instruction, then send.")
                    .font(.callout).foregroundStyle(.secondary).padding(.top, 8)
            }
            HStack(alignment: .bottom) {
                ReadyPromptsMenu(pick: pick)
                TextField("Message", text: $draft, selection: $insertion, axis: .vertical)
                    .lineLimit(1...8)
                    .textFieldStyle(.roundedBorder)
                    .focused($typing)
                    .onSubmit(send)
                if model.respondingIn != nil {
                    Button("Stop", systemImage: "stop.fill") { model.stop() }.keyboardShortcut(".")
                } else {
                    Button("Send", systemImage: "arrow.up", action: send)
                        .disabled(problem != nil || draft.allSatisfy(\.isWhitespace) || ReadyPrompt.isMissingText(draft))
                }
            }
            .padding()
        }
        .navigationTitle(conversation.title ?? String(localized: "New Conversation"))
        .onAppear {
            if model.wantsTyping { typing = true } else { sidebarFocus.wrappedValue = true }
            model.wantsTyping = false
        }
        // The conversation is already on screen when "New Conversation" reuses the empty one.
        .onChange(of: model.wantsTyping) {
            guard model.wantsTyping else { return }
            typing = true
            model.wantsTyping = false
        }
    }

    /// Puts a ready prompt in the message field, with the insertion point at the end. Never sends it.
    private func pick(_ ready: ReadyPrompt) {
        draft = ready.draft(replacing: draft)
        typing = true
        // Taking the focus selects everything, and a paste would then replace the instruction.
        Task { insertion = TextSelection(insertionPoint: draft.endIndex) }
    }

    private func send() {
        guard problem == nil, model.respondingIn == nil, !ReadyPrompt.isMissingText(draft) else { return }
        model.send(draft)
        draft = ""
    }
}

/// Shown in an empty conversation.
struct ReadyPromptsView: View {
    let pick: (ReadyPrompt) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text("What can I help with?").font(.title2).bold().accessibilityAddTraits(.isHeader)
                Text("Type a message below, or start with a ready-made prompt. You can change it before you send it. Conversations stay on this Mac.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(ReadyPrompt.Group.allCases, id: \.self) { group in
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: group.title).font(.headline).accessibilityAddTraits(.isHeader)
                        Text(verbatim: group.explanation).font(.callout).foregroundStyle(.secondary)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 8)], spacing: 8) {
                        ForEach(ReadyPrompt.all.filter { $0.group == group }) { ready in
                            Button { pick(ready) } label: {
                                Label(ready.title, systemImage: ready.symbol)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 6)
                            }
                            .help(Text(verbatim: ready.prompt))
                            .accessibilityHint("Puts this prompt in the message field")
                        }
                    }
                }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
    }
}

/// The same prompts, for a conversation that already has messages.
struct ReadyPromptsMenu: View {
    let pick: (ReadyPrompt) -> Void

    var body: some View {
        Menu("Ready-made prompts", systemImage: "lightbulb") {
            ForEach(ReadyPrompt.Group.allCases, id: \.self) { group in
                Section(group.title) {
                    ForEach(ReadyPrompt.all.filter { $0.group == group }) { ready in
                        Button(ready.title, systemImage: ready.symbol) { pick(ready) }
                    }
                }
            }
        }
        .labelStyle(.iconOnly)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Ready-made prompts")
    }
}

struct TurnView: View {
    let turn: Turn
    let responding: Bool
    let waiting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: turn.prompt)
                .padding(10)
                .background(.tint.opacity(0.18), in: .rect(cornerRadius: 12))
                .padding(.leading, 60)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel(Text(verbatim: String(localized: "You: \(turn.prompt)")))
            HStack {
                Label { Text(verbatim: appName) } icon: { Image(systemName: "sparkles") }.fontWeight(.semibold)
                if !responding && !turn.reply.isEmpty { CopyButton(title: "Copy reply", text: String(ReplyMarkdown.attributed(turn.reply).characters)) }
            }
            .font(.callout).foregroundStyle(.secondary)
            ForEach(turn.toolRuns) { ToolRunView(run: $0) }
            if !turn.reply.isEmpty { Text(ReplyMarkdown.attributed(turn.reply)).lineSpacing(3) }
            if responding { ProgressView().controlSize(.small) }
            if responding && waiting {
                Text("Waiting for macOS. If a permission dialog is open, answer it to continue.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if let failure = turn.failure {
                Label(failure, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
            }
        }
        .textSelection(.enabled)
    }
}

struct ConfirmationView: View {
    let request: ConfirmationRequest
    let answer: (Bool) -> Void
    /// A double-click on one request must not accept the next one, which appears in the same place.
    @State private var isReady = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "hand.raised.fill").font(.title2).foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                switch request {
                case .openFile(let path):
                    Text("Open this file?").font(.headline)
                    Text(verbatim: path.showingHiddenCharacters)
                case .createReminder(let title, let due):
                    Text("Create this reminder?").font(.headline)
                    Text(verbatim: title.showingHiddenCharacters)
                    if let due { Text(due, format: Date.FormatStyle(date: .complete, time: .shortened)) }
                }
                Text("Nothing happens until you choose.").font(.callout).foregroundStyle(.secondary)
            }
            .textSelection(.enabled)
            Spacer()
            Button("Cancel") { answer(false) }.keyboardShortcut(.cancelAction)
            Button("Allow") { answer(true) }.buttonStyle(.borderedProminent).disabled(!isReady)
        }
        .controlSize(.large)
        .task {
            try? await Task.sleep(for: .seconds(0.7))
            isReady = true
        }
        .padding()
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(.orange.opacity(0.4)) }
        .padding([.horizontal, .top])
    }
}

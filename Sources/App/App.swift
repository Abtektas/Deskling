import AssistantCore
import FoundationModels
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let brief = BriefRunner()

    /// The daily brief needs the app to run, so then closing the windows does not quit it.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !brief.schedule.isOn }
}

private let mainWindow = "main"

/// macOS puts a window back at launch without the name its place is saved under. Changes were then not saved, and the next
/// new window opened with an older size.
private struct FrameKeeper: NSViewRepresentable {
    final class Keeper: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Later, because macOS still puts the window in its place now.
            Task { [weak self] in
                guard let window = self?.window, window.frameAutosaveName.isEmpty else { return }
                let frame = window.frame
                window.setFrameAutosaveName(mainWindow)
                window.setFrame(frame, display: true)
                window.saveFrame(usingName: mainWindow)
            }
        }
    }

    func makeNSView(context: Context) -> Keeper { Keeper() }
    func updateNSView(_ view: Keeper, context: Context) {}
}

@main
struct AssistantApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = ChatModel()
    @Environment(\.openWindow) private var openWindow
    private var brief: BriefRunner { delegate.brief }

    var body: some Scene {
        Window(Text(verbatim: appName), id: mainWindow) {
            ContentView(model: model, brief: brief).followsTextSize().background(FrameKeeper())
        }
        .defaultSize(width: 1180, height: 800)
        // Not in the window: opened at login after its window was closed, the app has none, and a click on the notification needs one.
        .onChange(of: mainWindow, initial: true) {
            brief.show = {
                openWindow(id: mainWindow)
                model.selection = .brief
            }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Conversation") { model.newConversation() }.keyboardShortcut("n")
            }
            TextSizeCommands()
        }
    }
}

struct ContentView: View {
    @Bindable var model: ChatModel
    let brief: BriefRunner
    @FocusState private var isSidebarFocused: Bool

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model, focus: $isSidebarFocused)
                .navigationSplitViewColumnWidth(min: 200, ideal: 216)
        } detail: {
            if model.selection == .brief {
                BriefView(runner: brief)
            } else if let conversation = model.selected {
                ChatView(model: model, conversation: conversation, sidebarFocus: $isSidebarFocused).id(conversation.id)
            }
        }
        .onAppear {
            if model.selection == nil { model.selection = brief.schedule.isOn ? .brief : model.conversations.first.map { .conversation($0.id) } }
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
    @State private var position = ScrollPosition(edge: .bottom)
    /// False while an earlier part of the chat is being read.
    @State private var followsEnd = true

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
                .scrollPosition($position)
                // The anchor alone stays at the top when a chat that fitted in the window no longer does, and then new replies are not followed.
                .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { old, new in
                    if old.containerSize == new.containerSize && old.contentSize == new.contentSize {
                        followsEnd = new.visibleRect.maxY >= new.contentSize.height - 24
                    } else if followsEnd {
                        position.scrollTo(edge: .bottom)
                    }
                }
                .onChange(of: conversation.turns.count) {
                    followsEnd = true
                    position.scrollTo(edge: .bottom)
                }
            }

            if model.respondingIn == conversation.id, let request = model.confirmations.current,
               let id = model.confirmations.currentID {
                ConfirmationView(request: request) { model.confirmations.answer($0, for: id) }.id(id)
                    // The messages above give way first.
                    .layoutPriority(1)
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").padding(8)
            }
            if ReadyPrompt.isMissingText(draft) {
                Text("Paste or type your text below the instruction, then send.")
                    .scaledFont(.callout).foregroundStyle(.secondary).padding(.top, 8)
            }
            HStack(alignment: .bottom) {
                ReadyPromptsMenu(pick: pick)
                TextField("Message", text: $draft, selection: $insertion, axis: .vertical)
                    .lineLimit(1...8)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Message")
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
        // The split view asks for the smallest size of this column and makes the window's content at least that high. Without a
        // width, a text that wraps is measured one letter wide: over a thousand points, and the message bar left the window.
        .frame(minWidth: 380, minHeight: 0, alignment: .bottom)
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
                Text("What can I help with?").scaledFont(.title2).bold().accessibilityAddTraits(.isHeader)
                Text("Type a message below, or start with a ready-made prompt. You can change it before you send it. Conversations stay on this Mac.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(ReadyPrompt.Group.allCases, id: \.self) { group in
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: group.title).scaledFont(.headline).accessibilityAddTraits(.isHeader)
                        Text(verbatim: group.explanation).scaledFont(.callout).foregroundStyle(.secondary)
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
        Menu {
            ForEach(ReadyPrompt.Group.allCases, id: \.self) { group in
                Section(group.title) {
                    ForEach(ReadyPrompt.all.filter { $0.group == group }) { ready in
                        Button(ready.title, systemImage: ready.symbol) { pick(ready) }
                    }
                }
            }
        } label: {
            Image(systemName: "lightbulb")
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Ready-made prompts")
        .accessibilityLabel("Ready-made prompts")
        // Without this, macOS leaves out a menu that shows only an icon, and VoiceOver never finds it.
        .accessibilityHidden(false)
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
            .scaledFont(.callout).foregroundStyle(.secondary)
            ForEach(turn.toolRuns) { ToolRunView(run: $0) }
            if !turn.reply.isEmpty { Text(ReplyMarkdown.attributed(turn.reply)).lineSpacing(3) }
            if responding { ProgressView().controlSize(.small).accessibilityLabel("Writing a reply") }
            if responding && waiting {
                Text("Waiting for macOS. If a permission dialog is open, answer it to continue.")
                    .scaledFont(.callout).foregroundStyle(.secondary)
            }
            if let failure = turn.failure {
                Label(failure, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
            }
        }
        .textSelection(.enabled)
    }
}

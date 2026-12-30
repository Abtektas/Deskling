import AppKit
import AssistantCore
import SwiftUI
import Testing
@testable import App

/// The chat in a real window with the app's split view. It is behind all others, never gets the focus, and shows no saved conversation.
@MainActor
final class ChatWindow {
    struct Root: View {
        let model: ChatModel
        let conversation: Conversation
        @FocusState private var focus: Bool

        var body: some View {
            NavigationSplitView {
                List { Text(verbatim: "Row") }.navigationSplitViewColumnWidth(min: 200, ideal: 216)
            } detail: {
                ChatView(model: model, conversation: conversation, sidebarFocus: $focus)
            }
            .frame(minWidth: 620, minHeight: 420)
        }
    }

    /// Keeps its size on a screen that is smaller, such as the one of a test machine.
    private final class Window: NSWindow {
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    let model: ChatModel
    let window: NSWindow
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)

    init(responding: Bool = false, turns: Int = 2) {
        _ = NSApplication.shared.setActivationPolicy(.prohibited)
        var conversation = Conversation()
        conversation.turns = (1...turns).map { var turn = Turn(prompt: "Question \($0)"); turn.reply = "A short reply."; return turn }
        model = ChatModel(store: ConversationStore(directory: folder), respondingIn: responding ? conversation.id : nil)
        window = Window(contentRect: .init(x: 0, y: 0, width: 900, height: 600),
                        styleMask: [.titled, .resizable, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = NSHostingView(rootView: Root(model: model, conversation: conversation))
        view.sizingOptions = [.minSize]
        window.contentView = view
        window.orderBack(nil)
    }

    func close() { window.close() }

    func resize(_ width: CGFloat, _ height: CGFloat) async throws {
        window.setFrame(.init(x: 0, y: 0, width: width, height: height), display: true)
        try await settle()
    }

    func settle() async throws {
        try await Task.sleep(for: .milliseconds(400))
        window.layoutIfNeeded()
    }

    private func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
    private var views: [NSView] { window.contentView.map(all) ?? [] }
    /// The message field is the last one: a card above it can have a field too, even one that is scrolled out of its view.
    var field: NSTextField? {
        views.compactMap { $0 as? NSTextField }.last(where: \.isEditable)
    }
    var chatView: NSScrollView? {
        views.compactMap { $0 as? NSScrollView }.filter { !($0.documentView is NSTableView) }.max { $0.frame.height < $1.frame.height }
    }
    /// Points between the end of the chat and the end of what is visible of it. Nil when there is no chat.
    var restBelow: CGFloat? {
        chatView.flatMap { scroll in scroll.documentView.map { $0.frame.height - scroll.contentView.bounds.maxY + scroll.contentInsets.bottom } }
    }
    func place(_ view: NSView) -> CGRect { view.convert(view.bounds, to: nil) }

    func type(_ text: String) async throws {
        window.makeFirstResponder(field)
        (window.firstResponder as? NSTextView)?.insertText(text, replacementRange: .init(location: NSNotFound, length: 0))
        try await settle()
    }

    func expectWhole(_ what: String, _ size: CGSize, at location: SourceLocation = #_sourceLocation) throws {
        let split = try #require(views.first { $0 is NSSplitView }, sourceLocation: location)
        let field = try #require(field, sourceLocation: location)
        #expect(window.frame.size == size, "\(what): the window changed its size", sourceLocation: location)
        #expect(place(split).height <= size.height, "\(what): the content is higher than the window", sourceLocation: location)
        #expect(CGRect(origin: .zero, size: size).contains(place(field)) && place(field).minY < 60,
                "\(what): the message field is at \(place(field))", sourceLocation: location)
    }
}

@MainActor
@Suite(.serialized) struct ChatWindowTests {
    private let sizes = [CGSize(width: 1916, height: 1000), .init(width: 1180, height: 800), .init(width: 620, height: 472)]

    @Test func anApprovalKeepsTheMessageFieldInTheWindow() async throws {
        let chat = ChatWindow(responding: true)
        defer { chat.close() }
        let long = String(repeating: "Buy milk and bread for the week. ", count: 30)
        let requests: [(name: String, request: ConfirmationRequest)] = [
            ("reminder", .createReminder(title: "Buy milk", due: .now)), ("long reminder", .createReminder(title: long, due: .now)),
            ("file", .openFile(path: "/Users/Shared/list.txt")), ("long file", .openFile(path: "/Users/Shared/" + long)),
        ]
        for (name, request) in requests {
            let answer = Task { await chat.model.confirmations.ask(request) }
            for size in sizes {
                try await chat.resize(size.width, size.height)
                #expect(chat.model.confirmations.current != nil)
                try chat.expectWhole("\(name), \(size)", size)
            }
            chat.model.confirmations.answer(false, for: try #require(chat.model.confirmations.currentID))
            _ = await answer.value
        }
    }

    @Test func theLastReplyStaysInViewWhenTheWindowGetsSmaller() async throws {
        let chat = ChatWindow(turns: 8)
        defer { chat.close() }
        // Large first, where all of it fits, so that nothing is scrolled yet.
        for size in [CGSize(width: 1916, height: 1000), .init(width: 620, height: 472), .init(width: 1180, height: 800), .init(width: 620, height: 472)] {
            try await chat.resize(size.width, size.height)
            let rest = try #require(chat.restBelow)
            #expect(rest < 2, "\(size): \(rest) points are below the visible part")
        }
    }

    @Test func anEarlierPartStaysInViewWhileItIsRead() async throws {
        let chat = ChatWindow(turns: 30)
        defer { chat.close() }
        try await chat.resize(620, 472)
        #expect(try #require(chat.restBelow) < 2)
        let scroll = try #require(chat.chatView)
        scroll.contentView.scroll(to: .init(x: 0, y: 300))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await chat.settle()
        try await chat.resize(620, 600)
        #expect(try #require(chat.restBelow) > 500)
    }
}

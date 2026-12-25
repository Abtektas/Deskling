import AssistantCore
import SwiftUI

struct ConfirmationView: View {
    let request: ConfirmationRequest
    let answer: (Bool) -> Void
    @State private var gate = ConfirmationGate()

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "hand.raised.fill").scaledFont(.title2).foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                switch request {
                case .openFile(let path):
                    Text("Open this file?").scaledFont(.headline).accessibilityAddTraits(.isHeader)
                    WholeText(text: path.showingHiddenCharacters, gate: $gate)
                case .createReminder(let title, let due):
                    Text("Create this reminder?").scaledFont(.headline).accessibilityAddTraits(.isHeader)
                    WholeText(text: title.showingHiddenCharacters, gate: $gate)
                    if let due { Text(due, format: Date.FormatStyle(date: .complete, time: .shortened)).fixedSize(horizontal: false, vertical: true) }
                }
                Text(gate.isRead ? "Nothing happens until you choose." : "Read to the end to allow this.")
                    .scaledFont(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            // VoiceOver reads what is asked before the buttons that answer it.
            .accessibilityElement(children: .contain)
            Button("Cancel") { answer(false) }.keyboardShortcut(.cancelAction)
            Button("Allow") { answer(true) }.buttonStyle(.borderedProminent).disabled(!gate.canAllow)
        }
        .controlSize(.large)
        .task {
            // It appears away from the message field, where someone who uses VoiceOver would not notice it.
            AccessibilityNotification.Announcement(String(localized: "Your answer is needed before anything happens.")).post()
            // Cancelled when the request goes away, and then the pause is not over.
            guard (try? await Task.sleep(for: ConfirmationGate.pause)) != nil else { return }
            gate.pauseIsOver()
        }
        .padding()
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(.orange.opacity(0.4)) }
        .padding([.horizontal, .top])
    }
}

/// Never cuts its text off. A long one scrolls, with a button for those who use the keyboard or VoiceOver.
private struct WholeText: View {
    let text: String
    /// Told where the text is, so that it knows when the last line has been in view. At once when everything fits.
    @Binding var gate: ConfirmationGate
    private static let maxHeight: CGFloat = 110
    @State private var position = ScrollPosition()
    /// The text's place, seen from the visible part.
    @State private var frame = CGRect.zero
    @State private var shown: CGFloat = 0

    var body: some View {
        ScrollView {
            Text(verbatim: text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .scrollView) } action: { frame = $0; gate.saw(frame, visible: shown) }
        }
        .scrollPosition($position)
        .scrollBounceBehavior(.basedOnSize)
        .focusable(frame.height > shown + 1)
        .frame(minHeight: 34, maxHeight: max(34, min(frame.height, Self.maxHeight)))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shown = $0; gate.saw(frame, visible: shown) }
        if !gate.isRead {
            // Keeps a line of what was already read.
            Button("Show more") { position.scrollTo(y: shown - frame.minY - 26) }.buttonStyle(.link)
        }
    }
}

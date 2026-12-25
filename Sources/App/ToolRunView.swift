import AssistantCore
import SwiftUI

/// What a tool really returned. A long result starts folded, and is never left out silently.
struct ToolRunView: View {
    let run: ToolRun
    @State private var isOpen = false
    private static let foldedLines = 4

    private var lineCount: Int { run.output.split(whereSeparator: \.isNewline).count }
    private var isLong: Bool { lineCount > Self.foldedLines + 1 || run.output.count > 500 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                title.fontWeight(.medium)
                if run.status != .succeeded { Text(status).foregroundStyle(.secondary) }
            } icon: {
                Image(systemName: symbol).foregroundStyle(run.status == .succeeded ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(Text(status)).accessibilityAddTraits(.isStaticText)
            Text(verbatim: run.output).scaledFont(.callout).foregroundStyle(.secondary)
                .lineLimit(isLong && !isOpen ? Self.foldedLines : nil)
            if isLong {
                Button(isOpen ? "Show less" : "Show the whole result (\(lineCount) lines)") { isOpen.toggle() }
                    .buttonStyle(.link).scaledFont(.callout)
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }

    private var title: Text {
        switch run.tool {
        case "openApp": Text("Open an app")
        case "findFiles": Text("Find files")
        case "openFile": Text("Open a file")
        case "systemStatus": Text("Check this Mac")
        case "createReminder": Text("Create a reminder")
        case "calculate": Text("Calculate")
        default: Text(verbatim: run.tool)
        }
    }

    private var symbol: String {
        switch run.status {
        case .succeeded: "checkmark.circle"
        case .declined: "hand.raised"
        case .failed: "xmark.circle"
        }
    }

    private var status: LocalizedStringKey {
        switch run.status {
        case .succeeded: "Succeeded"
        case .declined: "Declined"
        case .failed: "Failed"
        }
    }
}

/// Copies exactly what is shown, never something that the text on screen does not say.
struct CopyButton: View {
    let title: LocalizedStringKey
    let text: String
    @State private var copies = 0

    var body: some View {
        Button(title, systemImage: copies > 0 ? "checkmark" : "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copies += 1
        }
        .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary).help(title)
        .task(id: copies) {
            guard copies > 0 else { return }
            do { try await Task.sleep(for: .seconds(1.5)); copies = 0 } catch {}
        }
    }
}

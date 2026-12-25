import SwiftUI

/// The size of the text, chosen in the View menu. macOS has no setting for this that reaches the text of the app.
enum TextSize {
    static let key = "textSize"
    static let steps = [1, 1.15, 1.3, 1.5]

    /// The step after or before the current one. Also right when the saved size is none of the steps.
    static func next(after size: Double) -> Double? { steps.first { $0 > size } }
    static func previous(before size: Double) -> Double? { steps.last { $0 < size } }
}

extension EnvironmentValues {
    @Entry var textScale: CGFloat = 1
}

struct TextSizeCommands: Commands {
    @AppStorage(TextSize.key) private var size = 1.0

    var body: some Commands {
        CommandGroup(before: .sidebar) {
            Button("Actual Size") { size = 1 }.keyboardShortcut("0").disabled(size == 1)
            Button("Make Text Bigger") { size = TextSize.next(after: size) ?? size }.keyboardShortcut("+").disabled(TextSize.next(after: size) == nil)
            Button("Make Text Smaller") { size = TextSize.previous(before: size) ?? size }.keyboardShortcut("-").disabled(TextSize.previous(before: size) == nil)
            Divider()
        }
    }
}

private struct ScaledText: ViewModifier {
    let font: Font
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View { content.font(font.scaled(by: scale)) }
}

private struct ScaledRoot: ViewModifier {
    @AppStorage(TextSize.key) private var size = 1.0

    func body(content: Content) -> some View {
        let scale = min(max(size, 1), TextSize.steps.last ?? 1)
        content.environment(\.textScale, scale).font(.body.scaled(by: scale))
    }
}

extension View {
    func scaledFont(_ font: Font) -> some View { modifier(ScaledText(font: font)) }
    /// For the root of a window.
    func followsTextSize() -> some View { modifier(ScaledRoot()) }
}

import AssistantCore
import SwiftUI

/// The brief looks like the front page of a newspaper: serif headlines on paper, split by thin lines.
enum Paper {
    static let background = color(0xFDFCF9, 0x1B1A19)
    static let text = color(0x1D1D1F, 0xF3F3F5)
    static let secondary = color(0x55555B, 0xB4B4BA)
    static let tertiary = color(0x77777E, 0x8F8F96)
    static let line = color(0xE3E3E6, 0x37373B)
    static let accent = color(0x0A66D6, 0x5EA8FF)
    static let orange = color(0xB45309, 0xFFB057)

    private static func color(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double(hex >> 16) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

private extension View {
    func type(_ size: CGFloat, _ height: CGFloat, _ weight: Font.Weight = .regular, _ design: Font.Design = .default, _ color: Color = Paper.text) -> some View {
        font(.system(size: size, weight: weight, design: design)).lineHeight(.exact(points: height)).foregroundStyle(color)
    }
}

private struct Hairline: View {
    var isVertical = false

    var body: some View { Rectangle().fill(Paper.line).frame(width: isVertical ? 1 : nil, height: isVertical ? nil : 1).accessibilityHidden(true) }
}

/// Lays out what `BriefScreen` holds.
struct BriefPage: View {
    static let narrow: CGFloat = 700
    let screen: BriefScreen
    let runner: BriefRunner
    let open: (BriefPart) -> Void
    @State private var width: CGFloat = 964
    @State private var height: CGFloat = 748
    /// The date and the thick line above the columns, and a margin below them.
    private static let aroundColumns: CGFloat = 84

    var body: some View {
        let isNarrow = width < Self.narrow
        PaperPage {
            VStack(alignment: .leading, spacing: 0) {
                header(isNarrow).padding(.top, 14).padding(.bottom, 14)
                Rectangle().fill(Paper.text).frame(height: 2).accessibilityHidden(true)
                notes
                if isNarrow {
                    VStack(alignment: .leading, spacing: 0) {
                        if hasDay || screen.alertCount > 0 {
                            VStack(alignment: .leading, spacing: 0) { dayAndAlert }.padding(.vertical, 22)
                            if screen.storyCount > 0 { Hairline().padding(.bottom, 4) }
                        }
                        main(isNarrow: true).padding(.top, 18)
                        if !screen.inShort.isEmpty { Hairline().padding(.bottom, 20) }
                        inShort(screen.inShort.count)
                    }
                } else {
                    HStack(alignment: .top, spacing: 0) {
                        main(isNarrow: false).padding(.top, 22).padding(.trailing, 30).frame(maxWidth: .infinity, alignment: .topLeading)
                        Hairline(isVertical: true)
                        // As many short headlines as the window has room for, so that the link to all stories is in sight.
                        WithHeight(height: height - Self.aroundColumns) {
                            ViewThatFits(in: .vertical) {
                                ForEach((1...max(screen.inShort.count, 1)).reversed(), id: \.self) { rail(shortCount: $0) }
                            }
                        }
                        .frame(width: 251, alignment: .topLeading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                if !footnotes.isEmpty {
                    Text(verbatim: footnotes.joined(separator: " ")).type(12, 16, .regular, .default, Paper.tertiary).padding(.top, 28)
                }
            }
            // On a very wide window the lines would get too long, and the lead would stand beside an empty area.
            .frame(maxWidth: 1040)
            .padding(.horizontal, isNarrow ? 24 : 36).padding(.bottom, 32)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
    }

    private func rail(shortCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            dayAndAlert
            if (hasDay || screen.alertCount > 0) && !screen.inShort.isEmpty { Hairline().padding(.vertical, 20) }
            inShort(shortCount)
        }
        .padding(.top, 22).padding(.leading, 26)
        // Drops a headline instead of cutting lines off.
        .fixedSize(horizontal: false, vertical: true)
    }

    private var hasDay: Bool { !screen.entries.isEmpty }

    private func header(_ isNarrow: Bool) -> some View {
        let layout = isNarrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 24))
        return TimelineView(.everyMinute) { context in
            layout {
                Text(screen.date, format: .dateTime.weekday(.wide).day().month(.wide)).type(34, 40, .semibold, .serif)
                    .fixedSize(horizontal: !isNarrow, vertical: true).accessibilityAddTraits(.isHeader)
                if !isNarrow { Spacer(minLength: 0) }
                if let next = screen.nextEvent(after: context.date) {
                    Text("First up: \(next.title) at \(next.start, format: .dateTime.hour().minute())").type(14, 20, .regular, .default, Paper.secondary).lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder private var notes: some View {
        VStack(alignment: .leading, spacing: 6) {
            if runner.timer.isWaitingForConnection {
                Label("Today's brief is waiting for an internet connection.", systemImage: "wifi.exclamationmark")
            }
            if let problem = runner.problem { Label(problem, systemImage: "exclamationmark.triangle") }
        }
        .type(13, 19, .regular, .default, Paper.secondary)
        .padding(.top, runner.timer.isWaitingForConnection || runner.problem != nil ? 12 : 0)
    }

    @ViewBuilder private func main(isNarrow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let lead = screen.lead {
                StoryButton(story: lead, size: isNarrow ? .leadNarrow : .lead)
            } else if screen.storyCount == 0 {
                Text("No news in this brief.").type(18, 26, .regular, .serif, Paper.secondary)
            }
            if isNarrow {
                ForEach(screen.grid) { story in
                    Hairline().padding(.top, 20)
                    StoryButton(story: story, size: .grid).padding(.top, 18)
                }
                Color.clear.frame(height: 20)
            } else {
                ForEach(Array(stride(from: 0, to: screen.grid.count, by: 2)), id: \.self) { first in
                    Hairline().padding(.top, first == 0 ? 26 : 0)
                    // An odd last story gets the whole row, so that no cell is empty.
                    HStack(alignment: .top, spacing: 0) {
                        StoryButton(story: screen.grid[first], size: .grid).padding(.top, 18).padding(.bottom, 26)
                            .padding(.trailing, first + 1 < screen.grid.count ? 22 : 0)
                        if first + 1 < screen.grid.count {
                            Hairline(isVertical: true)
                            StoryButton(story: screen.grid[first + 1], size: .grid).padding(.top, 18).padding(.bottom, 26).padding(.leading, 22)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder private var dayAndAlert: some View {
        if hasDay { DayView(entries: screen.entries) }
        if hasDay && screen.alertCount > 0 { Hairline().padding(.vertical, 20) }
        if screen.alertCount > 0 {
            VStack(alignment: .leading, spacing: 8) {
                if let alert = screen.alert { StoryButton(story: alert, size: .alert) }
                PageLink(title: screen.alertCount == 1 ? "All alerts" : "All \(screen.alertCount) alerts") { open(.alerts) }
            }
        }
    }

    @ViewBuilder private func inShort(_ count: Int) -> some View {
        if !screen.inShort.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                Text("In short").type(13, 18, .semibold).accessibilityAddTraits(.isHeader).padding(.bottom, -6)
                ForEach(screen.inShort.prefix(count)) { StoryButton(story: $0, size: .short) }
                PageLink(title: "All \(screen.storyCount) stories") { open(.stories) }
            }
        }
    }

    private var footnotes: [String] {
        (screen.hasTranslations ? [String(localized: "Translated on this Mac. May contain mistakes.")] : []) + screen.problems
    }
}

/// A page behind the front page.
enum BriefPart: Hashable {
    case alerts, stories
}

/// All alerts or all stories, in one column.
struct BriefPartPage: View {
    let part: BriefPart
    let screen: BriefScreen

    var body: some View {
        PaperPage {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(part == .alerts ? "All alerts" : "All stories").type(34, 40, .semibold, .serif).accessibilityAddTraits(.isHeader).padding(.top, 14).padding(.bottom, 14)
                Rectangle().fill(Paper.text).frame(height: 2).accessibilityHidden(true)
                ForEach(part == .alerts ? screen.alerts : screen.stories) { group in
                    HStack(alignment: .firstTextBaseline) {
                        group.id.title.type(13, 18, .semibold, .default, Paper.accent).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Text(group.stories.count, format: .number).type(12, 18, .regular, .default, Paper.tertiary).monospacedDigit()
                    }
                    .padding(.top, 30).padding(.bottom, 12)
                    ForEach(group.stories) { story in
                        Hairline()
                        StoryButton(story: story, size: .list).padding(.vertical, 14)
                    }
                }
                if part == .alerts && screen.alertsLeftOut > 0 {
                    Text("\(screen.alertsLeftOut) older or further official warnings are not shown. Check met.no and varsom.no.")
                        .type(12, 16, .regular, .default, Paper.tertiary).padding(.top, 20)
                }
            }
            .frame(maxWidth: 640).padding(.horizontal, 24).padding(.bottom, 32).frame(maxWidth: .infinity)
        }
    }
}

/// Offers its content this height. A scroll view offers none, so nothing could adapt to the window.
private struct WithHeight: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(.init(width: proposal.width, height: height)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .init(width: bounds.width, height: height))
    }
}

private struct PaperPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView { content }
            // Takes the first keyboard focus, so that the arrow keys scroll and no story looks selected.
            .focusable().focusEffectDisabled()
            .background { Paper.background.ignoresSafeArea() }
            .toolbar(removing: .title).toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
    }
}

private struct PageLink: View {
    let title: LocalizedStringKey
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) { Text(title).type(13, 18, .medium, .default, Paper.accent).underline(isHovered) }
            .buttonStyle(.plain).pointerStyle(.link).onHover { isHovered = $0 }
    }
}

private struct DayView: View {
    let entries: [BriefScreen.Entry]
    static let entriesShown = 6
    @State private var isShowingAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Your day").type(13, 18, .semibold).accessibilityAddTraits(.isHeader).padding(.bottom, 6)
            ForEach(Array(entries.prefix(isShowingAll ? .max : Self.entriesShown).enumerated()), id: \.offset) { _, entry in
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Group {
                        switch entry.kind {
                        case .allDay: Text("All day")
                        case .at(let start): Text(start, format: .dateTime.hour().minute()).monospacedDigit()
                        case .reminder(let isOverdue):
                            Text(verbatim: " ").overlay(alignment: .leading) { Circle().strokeBorder(Paper.tertiary, lineWidth: 1.5).frame(width: 14, height: 14) }
                                .accessibilityLabel(isOverdue ? "Overdue reminder" : "Reminder").help(isOverdue ? "Overdue reminder" : "Reminder")
                        }
                    }
                    .type(14, 20, .regular, .default, Paper.secondary).frame(width: 52, alignment: .leading)
                    Text(verbatim: entry.title + (entry.count > 1 ? " ×\(entry.count)" : "")).type(14, 20).lineLimit(2).help(Text(verbatim: entry.title))
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            }
            if entries.count > Self.entriesShown && !isShowingAll {
                PageLink(title: "Show all \(entries.count)") { isShowingAll = true }.padding(.top, 6)
            }
        }
    }
}

/// A story in one of the sizes of the page. A click shows the whole text, the original and the link.
private struct StoryButton: View {
    enum Size { case lead, leadNarrow, grid, short, alert, list }
    let story: BriefScreen.Story
    let size: Size
    @State private var isOpen = false
    @State private var isHovered = false

    var body: some View {
        Button { isOpen = true } label: {
            content.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .topLeading).contentShape(.rect)
        }
        .buttonStyle(.plain).pointerStyle(.link).onHover { isHovered = $0 }
        .accessibilityHint("Shows the whole text")
        .popover(isPresented: $isOpen, arrowEdge: size == .short || size == .alert ? .leading : .bottom) { StoryDetail(story: story) }
    }

    private var title: Text { Text(verbatim: story.shown.title).underline(isHovered, color: Paper.tertiary) }
    /// One paragraph, because only the first lines are shown.
    private var text: Text? { story.shown.text.flatMap { $0.isEmpty ? nil : Text(verbatim: $0.replacing("\n", with: " ")) } }
    private var caption: some View {
        Text(verbatim: story.caption).type(12, 16, .regular, .default, Paper.tertiary).lineLimit(1).truncationMode(.middle)
    }

    @ViewBuilder private var content: some View {
        switch size {
        case .lead, .leadNarrow:
            let isNarrow = size == .leadNarrow
            VStack(alignment: .leading, spacing: 0) {
                story.label.type(12, 16, .semibold, .default, Paper.accent).padding(.bottom, 6)
                title.type(isNarrow ? 34 : 44, isNarrow ? 38 : 48, .semibold, .serif).lineLimit(3).frame(maxWidth: 580, alignment: .leading)
                text?.type(18, 26, .regular, .serif, Paper.secondary).lineLimit(3).frame(maxWidth: 560, alignment: .leading).padding(.top, 12)
                caption.padding(.top, 7)
            }
        case .grid:
            VStack(alignment: .leading, spacing: 0) {
                story.label.type(12, 16, .semibold, .default, Paper.accent).padding(.bottom, 6)
                title.type(20, 25, .semibold, .serif).lineLimit(3)
                text?.type(13, 19, .regular, .default, Paper.secondary).lineLimit(2).padding(.top, 6)
                caption.padding(.top, 7)
            }
        case .list:
            VStack(alignment: .leading, spacing: 0) {
                title.type(20, 25, .semibold, .serif).lineLimit(3)
                text?.type(13, 19, .regular, .default, Paper.secondary).lineLimit(2).padding(.top, 6)
                caption.padding(.top, 7)
            }
        case .short:
            VStack(alignment: .leading, spacing: 4) {
                title.type(16, 21, .semibold, .serif).lineLimit(3)
                caption
            }
        case .alert:
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 13)).foregroundStyle(Paper.orange).accessibilityLabel("Official warning")
                    // The publisher's name in front takes room that the warning needs. It is in the caption of the whole text.
                    Text(verbatim: story.shown.title.replacing(#/^\p{Lu}{2,5}: /#, with: "")).underline(isHovered, color: Paper.tertiary)
                        .type(14, 20, .semibold).lineLimit(2)
                }
                text?.type(14, 20, .regular, .default, Paper.secondary).lineLimit(2)
            }
        }
    }
}

private struct StoryDetail: View {
    let story: BriefScreen.Story
    @State private var isShowingOriginal = false

    var body: some View {
        let isTranslated = story.translation == .translated && !isShowingOriginal
        let words = isTranslated ? story.shown : story.original
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: words.title).type(20, 25, .semibold, .serif)
                if let text = words.text { Text(verbatim: text).type(14, 21) }
                // A wrong word in a warning can be dangerous, so it never stands alone.
                if isTranslated && story.isWarning {
                    Text("Machine translation, can be wrong. The original:").type(12, 16, .regular, .default, Paper.tertiary)
                    Text(verbatim: [story.original.title, story.original.text].compactMap(\.self).joined(separator: "\n")).type(13, 19, .regular, .default, Paper.secondary)
                }
                Text(verbatim: story.ownCaption).type(12, 16, .regular, .default, Paper.tertiary)
                HStack(spacing: 16) {
                    if let link = story.link { CopyLink(link: link) }
                    if story.translation == .translated {
                        PageLink(title: isShowingOriginal ? "Show translation" : "Show original") { isShowingOriginal.toggle() }
                    }
                }
                ForEach(Array(story.others.enumerated()), id: \.offset) { _, other in
                    Hairline()
                    Text("Also in \(other.name)").type(12, 16, .semibold, .default, Paper.secondary)
                    Text(verbatim: [other.title, other.text].compactMap(\.self).joined(separator: "\n")).type(13, 19)
                    if let link = other.link { CopyLink(link: link) }
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).padding(20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 420).frame(maxHeight: 460).fixedSize(horizontal: false, vertical: true)
        .background { Paper.background.ignoresSafeArea() }
    }
}

private struct CopyLink: View {
    let link: URL
    @State private var isCopied = false

    var body: some View {
        PageLink(title: isCopied ? "Copied" : "Copy link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(link.absoluteString, forType: .string)
            isCopied = true
        }
        .help(Text(verbatim: link.absoluteString))
    }
}

private extension BriefScreen.Story {
    /// Only the source whose text is shown.
    var ownCaption: String { [source, age].compactMap(\.self).joined(separator: " · ") }

    /// "NRK · 2 h ago"
    var caption: String {
        // Two feeds of one website have the same short name.
        let names = sources.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        let source = names.count > 2 ? String(localized: "\(names[0]) and \(names.count - 1) others") : names.formatted(.list(type: .and))
        return [source, age].compactMap(\.self).joined(separator: " · ")
    }

    var label: Text { topic.map { Text($0.title) } ?? (sources.count > 1 ? Text("In several sources") : Text("Latest")) }
}

private extension BriefScreen.Group.Heading {
    var title: Text {
        switch self {
        case .onLand: Text("On land")
        case .atSea: Text("At sea")
        case .cancelled: Text("Cancelled")
        case .topic(let topic): Text(topic.title)
        case .source(let name, _): Text(verbatim: name)
        }
    }
}

private extension NewsTopic {
    var title: LocalizedStringKey {
        switch self {
        case .officialWarnings: "Official warnings"
        case .weatherAndSafety: "Weather and safety"
        case .transport: "Transport"
        case .pricesAndInterest: "Prices and interest rates"
        case .taxAndBenefits: "Tax and benefits"
        case .powerAndEnergy: "Power and energy"
        case .health: "Health"
        case .lawAndServices: "Law and public services"
        case .workAndSchool: "Work and school"
        }
    }
}

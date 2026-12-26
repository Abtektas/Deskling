import AssistantCore
import SwiftUI

/// The brief looks like the front page of a newspaper: serif headlines on paper. A thick line and a heading start a section
/// of news, and thin lines are only inside one. Everything beside the news is on a tinted panel.
enum Paper {
    static let background = color(0xFDFCF9, 0x1B1A19)
    static let text = color(0x1D1D1F, 0xF3F3F5, strong: (0x000000, 0xFFFFFF))
    static let secondary = color(0x55555B, 0xB4B4BA, strong: (0x2E2E32, 0xE0E0E4))
    static let tertiary = color(0x62626A, 0xA6A6AD, strong: (0x2E2E32, 0xE0E0E4))
    static let line = color(0xDCDBD8, 0x3D3C3A, strong: (0x77777A, 0x9A9AA0))
    static let accent = color(0x0A5CC2, 0x7DB9FF)

    /// `strong` is for people who turned on Increase Contrast.
    static func color(_ light: Int, _ dark: Int, alpha: (light: Double, dark: Double) = (1, 1), strong: (light: Int, dark: Int)? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let found = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            let isDark = found == .darkAqua || found == .accessibilityHighContrastDarkAqua
            var hex = isDark ? dark : light
            if let strong, found == .accessibilityHighContrastAqua || found == .accessibilityHighContrastDarkAqua { hex = isDark ? strong.dark : strong.light }
            return NSColor(srgbRed: Double(hex >> 16) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, alpha: isDark ? alpha.dark : alpha.light)
        })
    }
}

/// A colour that helps to find a kind of content again. It never stands alone: a heading or a label always says the same.
private struct Ink {
    let color: Color
    /// Behind a label of this colour.
    let tint: Color

    init(_ light: Int, _ dark: Int) {
        color = Paper.color(light, dark)
        tint = Paper.color(light, dark, alpha: (0.12, 0.18))
    }

    static let warning = Ink(0x8F3F00, 0xFFB057), events = Ink(0x0A4F9E, 0x8CC1FF), reminders = Ink(0x5B3FB0, 0xBBAAFF), plain = Ink(0x55555B, 0xB4B4BA)
}

private extension View {
    func type(_ size: CGFloat, _ height: CGFloat, _ weight: Font.Weight = .regular, _ design: Font.Design = .default, _ color: Color = Paper.text) -> some View {
        modifier(Typeset(font: .system(size: size, weight: weight, design: design), height: height)).foregroundStyle(color)
    }
}

private struct Typeset: ViewModifier {
    let font: Font, height: CGFloat
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View { content.scaledFont(font).lineHeight(.exact(points: height * scale)) }
}

private struct Hairline: View {
    var isVertical = false

    var body: some View { Rectangle().fill(Paper.line).frame(width: isVertical ? 1 : nil, height: isVertical ? nil : 1).accessibilityHidden(true) }
}

private extension View {
    /// VoiceOver reads all of this before what stands beside it. It would otherwise jump between the columns.
    func readTogether() -> some View { accessibilityElement(children: .contain) }
}

/// Starts a section of news.
private struct SectionHeading: View {
    let title: Text
    var symbol: String?
    var size: CGFloat = 17
    var count: Int?
    var color = Paper.text
    /// The first section of the page stands right under its thick line.
    var hasLine = true
    var space: CGFloat = 32

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasLine { Rectangle().fill(color).frame(height: 2).accessibilityHidden(true).padding(.bottom, 12) }
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if let symbol { Image(systemName: symbol).scaledFont(.system(size: size - 4)).foregroundStyle(Paper.secondary).accessibilityHidden(true) }
                title.type(size, size + 5, .semibold, .serif, color).accessibilityAddTraits(.isHeader)
                if let count {
                    Spacer()
                    Text(count, format: .number).type(13, size + 5, .regular, .default, Paper.secondary).monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.top, space).padding(.bottom, 12)
    }
}

/// A section beside the news. The shared background shows what belongs together.
private struct Panel<Content: View>: View {
    let title: LocalizedStringKey
    let symbol: String
    let background: Color
    var color = Paper.text
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: symbol).scaledFont(.system(size: 14, weight: .semibold)).accessibilityHidden(true)
                Text(title).type(17, 22, .semibold, .serif, color).accessibilityAddTraits(.isHeader)
            }
            .foregroundStyle(color)
            content
        }
        .frame(maxWidth: .infinity, alignment: .topLeading).padding(16)
        .background(background, in: .rect(cornerRadius: 10))
        .readTogether()
    }
}

/// Lays out what `BriefScreen` holds.
struct BriefPage: View {
    static let narrow: CGFloat = 700
    let screen: BriefScreen
    let runner: BriefRunner
    let open: (BriefPart) -> Void
    /// Widths that hold text grow with it, so that bigger text gives one column sooner.
    @Environment(\.textScale) private var scale
    @State private var width: CGFloat = 964
    @State private var height: CGFloat = 748
    /// The date and the thick line above the columns, and a margin below them.
    private static let aroundColumns: CGFloat = 108

    var body: some View {
        let isNarrow = width < Self.narrow * scale
        PaperPage {
            VStack(alignment: .leading, spacing: 0) {
                header(isNarrow).padding(.top, 14).padding(.bottom, 14)
                Rectangle().fill(Paper.text).frame(height: 2).accessibilityHidden(true)
                notes
                if isNarrow {
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(spacing: 16) { alertsAndDay }.padding(.top, 16)
                        main(isNarrow: true)
                        inShort(screen.inShort.count).padding(.top, 32)
                    }
                } else {
                    HStack(alignment: .top, spacing: 0) {
                        main(isNarrow: false).readTogether().padding(.trailing, 28).frame(maxWidth: .infinity, alignment: .topLeading)
                        // As many short headlines as the window has room for, so that the link to all stories is in sight.
                        WithHeight(height: height - Self.aroundColumns * scale) {
                            ViewThatFits(in: .vertical) {
                                ForEach((1...max(screen.inShort.count, 1)).reversed(), id: \.self) { rail(shortCount: $0) }
                            }
                        }
                        .frame(width: 276 * scale, alignment: .topLeading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                // Otherwise this link is under "In short".
                if screen.inShort.isEmpty, screen.storyCount > 0 {
                    PageLink(title: "All \(screen.storyCount) stories") { open(.stories(at: nil)) }.padding(.top, 28)
                }
                if screen.worldCount > 0 {
                    PageLink(title: "Other world news (\(screen.worldCount))") { open(.world) }.padding(.top, 28)
                }
                if !footnotes.isEmpty {
                    Text(verbatim: footnotes.joined(separator: " ")).type(12, 16, .regular, .default, Paper.tertiary).padding(.top, 28)
                }
            }
            // On a very wide window the lines would get too long, and the lead would stand beside an empty area.
            .frame(maxWidth: 1040 * scale)
            .padding(.horizontal, isNarrow ? 24 : 36).padding(.bottom, 32)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
    }

    private func rail(shortCount: Int) -> some View {
        VStack(spacing: 16) {
            alertsAndDay
            inShort(shortCount)
        }
        .padding(.top, 16)
        // Drops a headline instead of cutting lines off.
        .fixedSize(horizontal: false, vertical: true)
    }

    private var hasReminders: Bool { !screen.reminders.isEmpty || !screen.overdue.isEmpty }
    private var hasPanelsAbove: Bool { screen.alertCount > 0 || screen.noAlerts != nil || !screen.events.isEmpty || hasReminders }

    private func header(_ isNarrow: Bool) -> some View {
        TimelineView(.everyMinute) { context in
            let next = screen.nextEvent(after: context.date).map {
                Text("First up: \($0.title) at \($0.start, format: .dateTime.hour().minute())").type(14, 20, .regular, .default, Paper.secondary).lineLimit(1)
            }
            let glance = Text(verbatim: screen.glance).type(14, 20, .medium, .default, Paper.secondary)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 24) {
                    Text(screen.date, format: .dateTime.weekday(.wide).day().month(.wide)).type(34, 40, .semibold, .serif)
                        .fixedSize(horizontal: !isNarrow, vertical: true).accessibilityAddTraits(.isHeader)
                    if !isNarrow {
                        Spacer(minLength: 0)
                        next
                    }
                }
                if isNarrow, let next {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 24) {
                            glance
                            Spacer(minLength: 0)
                            next
                        }
                        glance
                    }
                } else if !screen.glance.isEmpty { glance }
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
                let isFirst = !isNarrow || !hasPanelsAbove
                SectionHeading(title: Text("Top story"), symbol: "star", hasLine: !isFirst, space: isFirst ? 16 : 32)
                HStack(spacing: 16) {
                    Rectangle().fill(lead.ink.color).frame(width: 4).accessibilityHidden(true)
                    story(lead, isNarrow ? .leadNarrow : .lead)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else if screen.storyCount == 0 {
                Text(screen.worldCount == 0 ? "No news in this brief." : "No Norwegian or Nordic news in this brief.").type(18, 26, .regular, .serif, Paper.secondary)
            }
            if !screen.grid.isEmpty { SectionHeading(title: Text("More news"), symbol: "newspaper") }
            if isNarrow {
                ForEach(screen.grid) { story in
                    if story.id != screen.grid.first?.id { Hairline().padding(.vertical, 16) }
                    self.story(story, .grid)
                }
            } else {
                ForEach(Array(stride(from: 0, to: screen.grid.count, by: 2)), id: \.self) { first in
                    if first > 0 { Hairline().padding(.vertical, 18) }
                    // An odd last story gets the whole row, so that no cell is empty.
                    HStack(alignment: .top, spacing: 0) {
                        story(screen.grid[first], .grid)
                            .padding(.trailing, first + 1 < screen.grid.count ? 22 : 0)
                        if first + 1 < screen.grid.count {
                            Hairline(isVertical: true)
                            story(screen.grid[first + 1], .grid).padding(.leading, 22)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !screen.nordic.isEmpty { nordic(isNarrow: isNarrow) }
        }
    }

    /// Short stories from the neighbours. The country says where each one is from.
    @ViewBuilder private func nordic(isNarrow: Bool) -> some View {
        SectionHeading(title: Text("Nordic"), symbol: "globe.europe.africa", hasLine: screen.lead != nil, space: screen.lead != nil ? 32 : 16)
        let columns = isNarrow ? 1 : 2
        ForEach(Array(stride(from: 0, to: screen.nordic.count, by: columns)), id: \.self) { first in
            if first > 0 { Hairline().padding(.vertical, 12) }
            HStack(alignment: .top, spacing: 44) {
                ForEach(screen.nordic[first..<min(first + columns, screen.nordic.count)]) { story in
                    VStack(alignment: .leading, spacing: 6) {
                        if let country = story.country {
                            PillButton(title: Text(verbatim: country.name), ink: .plain) { open(.stories(at: .country(country))) }
                                .accessibilityHint("Shows all stories from this country")
                        }
                        StoryButton(story: story, size: .short)
                    }
                    .readTogether()
                }
            }
        }
    }

    /// A story under its label. The label of a topic leads to all stories about it.
    private func story(_ story: BriefScreen.Story, _ size: StoryButton.Size) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if let topic = story.topic {
                PillButton(title: Text(topic.title), ink: topic.ink) { open(.stories(at: .topic(topic))) }
                    .accessibilityHint("Shows all stories about this")
            } else {
                Pill(title: story.label, ink: .plain)
            }
            StoryButton(story: story, size: size)
        }
        .readTogether()
    }

    @ViewBuilder private var alertsAndDay: some View {
        if screen.alertCount > 0 {
            Panel(title: "Official warnings", symbol: "exclamationmark.triangle.fill", background: Paper.color(0xFDEBD3, 0x3A2A14), color: Ink.warning.color) {
                if let alert = screen.alert { StoryButton(story: alert, size: .alert) }
                PageLink(title: screen.alertCount == 1 ? "All alerts" : "All \(screen.alertCount) alerts") { open(.alerts) }
            }
        } else if let none = screen.noAlerts {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: "checkmark.circle").scaledFont(.system(size: 12)).accessibilityHidden(true)
                Text(verbatim: none)
            }
            .type(13, 18, .regular, .default, Paper.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        if !screen.alertProblems.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: "exclamationmark.circle").scaledFont(.system(size: 12)).accessibilityHidden(true)
                Text(verbatim: (screen.alertProblems + [String(localized: "There may be official warnings that are not shown.")]).joined(separator: " "))
            }
            .type(13, 18, .regular, .default, Paper.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        if !screen.events.isEmpty {
            Panel(title: "Your day", symbol: "calendar", background: Paper.color(0xE6F0FB, 0x18283B), color: Ink.events.color) {
                EntryList(entries: screen.events)
                if !hasReminders { olderReminders }
            }
        }
        if hasReminders {
            Panel(title: "Reminders", symbol: "checklist", background: Paper.color(0xECE9FA, 0x2A2540), color: Ink.reminders.color) {
                if !screen.reminders.isEmpty {
                    label("Today")
                    EntryList(entries: screen.reminders)
                }
                if !screen.overdue.isEmpty {
                    label("Overdue").padding(.top, screen.reminders.isEmpty ? 0 : 6)
                    EntryList(entries: screen.overdue)
                }
                olderReminders
            }
        }
    }

    private var olderRemindersNote: String? {
        screen.olderReminders > 0 ? String(localized: "Older reminders not shown: \(screen.olderReminders). The Reminders app has all of them.") : nil
    }
    @ViewBuilder private var olderReminders: some View {
        if let olderRemindersNote { Text(verbatim: olderRemindersNote).type(12, 16, .regular, .default, Paper.tertiary) }
    }

    private static let quiet = Paper.color(0xF1EEE6, 0x272523)

    private func label(_ title: LocalizedStringKey) -> some View {
        Text(title).type(12, 16, .semibold, .default, Ink.reminders.color).accessibilityAddTraits(.isHeader).padding(.bottom, -4)
    }

    @ViewBuilder private func inShort(_ count: Int) -> some View {
        if !screen.inShort.isEmpty {
            Panel(title: "In short", symbol: "list.bullet", background: Self.quiet) {
                ForEach(screen.inShort.prefix(count)) { story in
                    if story.id != screen.inShort.first?.id { Hairline() }
                    StoryButton(story: story, size: .short)
                }
                PageLink(title: "All \(screen.storyCount) stories") { open(.stories(at: nil)) }.padding(.top, 2)
            }
        }
    }

    private var footnotes: [String] {
        var notes = screen.hasTranslations ? [String(localized: "Translated on this Mac. May contain mistakes.")] : []
        // These have no place of their own when there is nothing else to show there.
        if screen.events.isEmpty, !hasReminders, let olderRemindersNote { notes.append(olderRemindersNote) }
        if screen.alertCount == 0, screen.alertsLeftOut + screen.alertsElsewhere > 0 {
            notes.append(String(localized: "Warnings not shown: \(screen.alertsLeftOut) older, \(screen.alertsElsewhere) for other places."))
        }
        if screen.earlierLeftOut > 0 { notes.append(BriefPartPage.earlierNote(screen)) }
        return notes + screen.problems
    }
}

/// What was read but is not in the brief, so that nothing is left out silently.
private struct AlertsLeftOut: View {
    let screen: BriefScreen

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if screen.alertsLeftOut > 0 { Text("\(screen.alertsLeftOut) older or further official warnings are not shown. Check met.no and varsom.no.") }
            if screen.alertsElsewhere > 0 { Text("Not shown because they name other places: \(screen.alertsElsewhere) from Varsom.") }
        }
        .type(12, 16, .regular, .default, Paper.tertiary)
    }
}

/// A page behind the front page.
enum BriefPart: Hashable {
    case alerts
    /// Opens at a topic or a country when there is one.
    case stories(at: BriefScreen.Group.Heading?)
    case world

    var title: LocalizedStringKey {
        switch self {
        case .alerts: "All alerts"
        case .stories: "All stories"
        case .world: "Other world news"
        }
    }
}

/// All alerts in one column, or all stories in a block for each topic, country or source.
struct BriefPartPage: View {
    let part: BriefPart
    let screen: BriefScreen
    @Environment(\.textScale) private var scale
    /// The blocks that show all of their stories.
    @State private var opened: Set<BriefScreen.Group.Heading> = []

    /// The way to a topic must not lead to its button at the top, which has the heading as its identity.
    private struct Block: Hashable { let heading: BriefScreen.Group.Heading }

    static func earlierNote(_ screen: BriefScreen) -> String {
        String(localized: "Left out because an earlier brief had them: \(screen.earlierLeftOut).")
    }

    private var groups: [BriefScreen.Group] {
        switch part {
        case .alerts: screen.alerts
        case .stories: screen.stories
        case .world: screen.world
        }
    }

    var body: some View {
        // Measured before the first layout, so that opening the page at a topic lands on its start.
        GeometryReader { area in
            ScrollViewReader { page in
                PaperPage {
                    // Not lazy, because the way to a topic would be a guess while the stories before it have no height yet.
                    VStack(alignment: .leading, spacing: 0) {
                        Text(part.title).type(34, 40, .semibold, .serif).accessibilityAddTraits(.isHeader).padding(.top, 14).padding(.bottom, 14)
                        if part != .alerts && groups.count > 1 {
                            Lines {
                                ForEach(groups) { group in
                                    PillButton(title: group.id.title, ink: group.id.ink, count: group.stories.count) {
                                        withAnimation { page.scrollTo(Block(heading: group.id), anchor: .top) }
                                    }
                                    .accessibilityLabel(group.id.title).accessibilityValue(Text(group.stories.count, format: .number)).accessibilityHint("Scrolls to these stories")
                                }
                            }
                            .padding(.bottom, 24)
                        }
                        if part != .alerts {
                            VStack(spacing: 20) {
                                ForEach(groups) { group in
                                    StoryBlock(group: group, columns: area.size.width < BriefPage.narrow * scale ? 1 : 2, isOpen: opened.contains(group.id)) {
                                        opened.formSymmetricDifference([group.id])
                                    }
                                    .id(Block(heading: group.id))
                                }
                            }
                            if screen.earlierLeftOut > 0 {
                                Text(verbatim: Self.earlierNote(screen)).type(12, 16, .regular, .default, Paper.tertiary).padding(.top, 20)
                            }
                        } else {
                            ForEach(groups) { group in
                                VStack(alignment: .leading, spacing: 0) {
                                    SectionHeading(title: group.id.title, size: 20, count: group.stories.count, color: group.id.color, space: 0)
                                    ForEach(group.stories) { story in
                                        if story.id != group.stories.first?.id { Hairline().padding(.vertical, 14) }
                                        StoryButton(story: story, size: .list)
                                    }
                                }
                                .padding(.bottom, group.id == groups.last?.id ? 0 : 40)
                                .id(Block(heading: group.id))
                            }
                            AlertsLeftOut(screen: screen).padding(.top, 24)
                        }
                    }
                    .frame(maxWidth: (part == .alerts ? 640 : 1040) * scale).padding(.horizontal, 24).padding(.bottom, 32).frame(maxWidth: .infinity)
                }
                .onAppear {
                    if case .stories(let heading?) = part { page.scrollTo(Block(heading: heading), anchor: .top) }
                }
            }
        }
    }
}

/// The stories under one heading. Only the first one has its text, and long blocks open on request, so that the page is
/// quick to look through.
private struct StoryBlock: View {
    /// The first one, and an even number for the two columns. One more is shown instead of a button for it.
    private var shown: Int { group.stories.count == 6 ? 6 : 5 }
    let group: BriefScreen.Group
    let columns: Int
    let isOpen: Bool
    let toggle: () -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        let ink = group.id.ink, rest = group.stories.prefix(isOpen ? .max : shown).dropFirst()
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                group.id.title.type(20, 26, .semibold, .serif, ink.color).accessibilityAddTraits(.isHeader)
                Text(group.stories.count, format: .number).type(13, 26, .regular, .default, Paper.secondary).monospacedDigit()
            }
            .padding(.bottom, 10)
            if let first = group.stories.first { StoryButton(story: first, size: .first).frame(maxWidth: 680 * scale, alignment: .leading) }
            // Row by row, so that the order of time stays easy to follow.
            ForEach(Array(stride(from: rest.startIndex, to: rest.endIndex, by: columns)), id: \.self) { start in
                Hairline().padding(.vertical, 12)
                HStack(alignment: .top, spacing: 32) {
                    ForEach(start..<start + columns, id: \.self) { index in
                        if index < rest.endIndex { StoryButton(story: rest[index], size: .headline) } else { Color.clear.frame(height: 1).accessibilityHidden(true) }
                    }
                }
            }
            if group.stories.count > shown {
                PageLink(title: isOpen ? "Show fewer" : "Show all \(group.stories.count)", action: toggle).padding(.top, 16)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Paper.color(0xF6F3EB, 0x242220))
        .overlay(alignment: .top) { Rectangle().fill(ink.color).frame(height: 3).accessibilityHidden(true) }
        .clipShape(.rect(cornerRadius: 10))
        .readTogether()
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

/// Events with their time in front, or reminders with a circle in front and their time behind.
private struct EntryList: View {
    let entries: [BriefScreen.Entry]
    static let entriesShown = 5
    @Environment(\.textScale) private var scale
    @State private var isShowingAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(entries.prefix(isShowingAll ? .max : Self.entriesShown).enumerated()), id: \.offset) { _, entry in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    switch entry.kind {
                    case .allDay: time(Text("All day")).frame(width: 46 * scale, alignment: .leading)
                    case .at(let start): time(Text(start, format: .dateTime.hour().minute())).frame(width: 46 * scale, alignment: .leading)
                    case .today, .overdue: Image(systemName: "circle").scaledFont(.system(size: 13)).foregroundStyle(Ink.reminders.color).accessibilityHidden(true)
                    }
                    Text(verbatim: entry.title + (entry.count > 1 ? " ×\(entry.count)" : "")).type(14, 20).lineLimit(2).help(Text(verbatim: entry.title))
                    switch entry.kind {
                    case .today(let due?):
                        Spacer(minLength: 0)
                        time(Text(due, format: .dateTime.hour().minute()))
                    case .overdue(let due):
                        Spacer(minLength: 0)
                        time(Text(due, format: .dateTime.weekday().day()))
                    default: EmptyView()
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if entries.count > Self.entriesShown && !isShowingAll {
                PageLink(title: "Show all \(entries.count)") { isShowingAll = true }
            }
        }
    }

    private func time(_ text: Text) -> some View { text.type(13, 20, .medium, .default, Paper.secondary).monospacedDigit().lineLimit(1).fixedSize() }
}

/// Says what a story is about, in the colour of its topic.
private struct Pill: View {
    let title: Text
    let ink: Ink
    var count: Int?
    var isHovered = false

    var body: some View {
        HStack(spacing: 5) {
            title.fontWeight(.semibold).underline(isHovered)
            if let count { Text(count, format: .number).monospacedDigit() }
        }
        .type(12, 16, .regular, .default, ink.color).lineLimit(1).truncationMode(.middle)
        .padding(.horizontal, 8).padding(.vertical, 2).background(ink.tint, in: .capsule)
    }
}

private struct PillButton: View {
    let title: Text
    let ink: Ink
    var count: Int?
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) { Pill(title: title, ink: ink, count: count, isHovered: isHovered).contentShape(.capsule) }
            .buttonStyle(.plain).pointerStyle(.link).onHover { isHovered = $0 }
    }
}

/// Puts its views in lines, as many as fit in each.
private struct Lines: Layout {
    static let gap: CGFloat = 8

    private func places(_ subviews: Subviews, _ width: CGFloat) -> (points: [CGPoint], sizes: [CGSize], height: CGFloat) {
        var points: [CGPoint] = [], sizes: [CGSize] = [], x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        for view in subviews {
            let ideal = view.sizeThatFits(.unspecified)
            // One that is wider than the page is cut off instead of standing out.
            let size = CGSize(width: min(ideal.width, width), height: ideal.height)
            if x > 0, x + size.width > width { (x, y, height) = (0, y + height + Self.gap, 0) }
            points.append(CGPoint(x: x, y: y))
            sizes.append(size)
            x += size.width + Self.gap
            height = max(height, size.height)
        }
        return (points, sizes, y + height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let found = places(subviews, width)
        return CGSize(width: width.isFinite ? width : zip(found.points, found.sizes).map { $0.x + $1.width }.max() ?? 0, height: found.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let found = places(subviews, bounds.width)
        for (index, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + found.points[index].x, y: bounds.minY + found.points[index].y), proposal: .init(found.sizes[index]))
        }
    }
}

/// A story in one of the sizes of the page. A click shows the whole text, the original and the link.
private struct StoryButton: View {
    enum Size { case lead, leadNarrow, grid, short, alert, list, first, headline }
    let story: BriefScreen.Story
    let size: Size
    @Environment(\.textScale) private var scale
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
                title.type(isNarrow ? 34 : 44, isNarrow ? 38 : 48, .semibold, .serif).lineLimit(3)
                    // Without this, a title of two lines was cut off after the first one.
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 580 * scale, alignment: .leading)
                text?.type(18, 26, .regular, .serif, Paper.secondary).lineLimit(3).frame(maxWidth: 560 * scale, alignment: .leading).padding(.top, 12)
                caption.padding(.top, 7)
            }
        case .grid:
            VStack(alignment: .leading, spacing: 0) {
                title.type(20, 25, .semibold, .serif).lineLimit(3)
                text?.type(14, 20, .regular, .default, Paper.secondary).lineLimit(3).padding(.top, 6)
                caption.padding(.top, 7)
            }
        case .list:
            VStack(alignment: .leading, spacing: 0) {
                title.type(20, 25, .semibold, .serif).lineLimit(3)
                text?.type(14, 20, .regular, .default, Paper.secondary).lineLimit(3).padding(.top, 6)
                caption.padding(.top, 7)
            }
        case .first:
            VStack(alignment: .leading, spacing: 0) {
                title.type(18, 23, .semibold, .serif).lineLimit(3)
                text?.type(14, 20, .regular, .default, Paper.secondary).lineLimit(2).padding(.top, 4)
                caption.padding(.top, 5)
            }
        case .headline:
            VStack(alignment: .leading, spacing: 3) {
                title.type(15, 20, .medium).lineLimit(2)
                caption
            }
        case .short:
            VStack(alignment: .leading, spacing: 4) {
                title.type(16, 21, .semibold, .serif).lineLimit(3)
                caption
            }
        case .alert:
            VStack(alignment: .leading, spacing: 4) {
                // The publisher's name in front takes room that the warning needs. It is in the caption of the whole text.
                Text(verbatim: story.shown.title.replacing(#/^\p{Lu}{2,5}: /#, with: "")).underline(isHovered, color: Paper.tertiary)
                    .type(15, 20, .semibold).lineLimit(3)
                text?.type(14, 20, .regular, .default, Paper.secondary).lineLimit(2)
            }
        }
    }
}

private struct StoryDetail: View {
    let story: BriefScreen.Story
    @Environment(\.textScale) private var scale
    @State private var isShowingOriginal = false

    var body: some View {
        let isTranslated = story.translation == .translated && !isShowingOriginal
        let words = isTranslated ? story.shown : story.original
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: words.title).type(20, 25, .semibold, .serif).accessibilityAddTraits(.isHeader)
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
                if !story.more.isEmpty {
                    Hairline()
                    Text("More on this").type(17, 22, .semibold, .serif).accessibilityAddTraits(.isHeader)
                    ForEach(story.more) { report in
                        let words = isShowingOriginal ? report.original : report.shown
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: words.title).type(14, 19, .semibold)
                            if let text = words.text { Text(verbatim: text).type(13, 19) }
                            Text(verbatim: report.caption).type(12, 16, .regular, .default, Paper.tertiary)
                            if let link = report.link { CopyLink(link: link) }
                        }
                    }
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).padding(20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 420 * scale).frame(maxHeight: 460 * scale).fixedSize(horizontal: false, vertical: true)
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
}

private extension BriefScreen.Group.Heading {
    var title: Text {
        switch self {
        case .onLand: Text("On land")
        case .atSea: Text("At sea")
        case .cancelled: Text("Cancelled")
        case .topic(let topic): Text(topic.title)
        case .source(let name, _): Text(verbatim: name)
        case .country(let country): Text(verbatim: country.name)
        }
    }
}

private extension BriefScreen.Story {
    var ink: Ink { topic?.ink ?? .plain }
    /// For a story without a topic.
    var label: Text { Set(sources).count > 1 ? Text("In several sources") : Text("Latest") }
}

private extension BriefScreen.Group.Heading {
    var ink: Ink {
        switch self {
        case .onLand, .atSea: .warning
        case .topic(let topic): topic.ink
        case .cancelled, .source, .country: .plain
        }
    }
    var color: Color {
        switch self {
        case .cancelled, .source, .country: Paper.text
        default: ink.color
        }
    }
}

private extension NewsTopic {
    var ink: Ink {
        switch self {
        case .officialWarnings: .warning
        case .weatherAndSafety: Ink(0xB23A0A, 0xFF9E6B)
        case .transport: Ink(0x0B5FA5, 0x7DBBFF)
        case .pricesAndInterest: Ink(0x1F6F3A, 0x7FD69A)
        case .taxAndBenefits: Ink(0x0B6B63, 0x6FD3C8)
        case .powerAndEnergy: Ink(0x7F5600, 0xF0C04F)
        case .health: Ink(0xA81E54, 0xFF92B8)
        case .lawAndServices: Ink(0x5B3FB0, 0xBBAAFF)
        case .workAndSchool: Ink(0x7A431C, 0xE0AE86)
        }
    }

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

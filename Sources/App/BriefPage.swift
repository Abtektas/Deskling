import AssistantCore
import SwiftUI

/// The brief is a page of coloured cards, one for each section. The colour of a section is the same everywhere.
enum Paper {
    static let background = color(0xF4F2ED, 0x171716)
    static let card = color(0xFFFFFF, 0x222221)
    static let text = color(0x1D1D1F, 0xF3F3F5, strong: (0x000000, 0xFFFFFF))
    static let secondary = color(0x45454B, 0xC4C4C9, strong: (0x2E2E32, 0xE0E0E4))
    static let tertiary = color(0x66666D, 0xA6A6AD, strong: (0x2E2E32, 0xE0E0E4))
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

/// The colours of one kind of content. They never stand alone: a heading always says the same. White on `solid`, and `ink`
/// on a card or on `tint`, have a contrast of more than 5 to 1.
private struct Hue {
    let solid: Color, tint: Color, ink: Color

    init(_ solid: Int, _ tint: Int, dark: (solid: Int, tint: Int, ink: Int)) {
        self.solid = Paper.color(solid, dark.solid)
        self.tint = Paper.color(tint, dark.tint)
        ink = Paper.color(solid, dark.ink)
    }

    static let warning = Hue(0x8F3F00, 0xFDEBD3, dark: (0x85420F, 0x3A2A14, 0xFFB057))
    static let events = Hue(0x0A4F9E, 0xE6F0FB, dark: (0x1B5486, 0x18283B, 0x8CC1FF))
    static let reminders = Hue(0x5B3FB0, 0xECE9FA, dark: (0x51399A, 0x2A2540, 0xBBAAFF))
}

private extension NewsSection {
    var hue: Hue {
        switch self {
        case .crime: Hue(0xB3261E, 0xFBE9E7, dark: (0x8E2A24, 0x33201E, 0xFF9D94))
        case .weather: Hue(0x0B63B0, 0xE4F0FB, dark: (0x1B5486, 0x1A2836, 0x86C2FF))
        case .politics: Hue(0x6240B5, 0xEEE9FA, dark: (0x51399A, 0x272138, 0xC2AEFF))
        case .money: Hue(0x1B7340, 0xE3F4E9, dark: (0x1F6039, 0x1A2C21, 0x82D9A0))
        case .health: Hue(0x0A6E72, 0xDFF3F3, dark: (0x14595D, 0x182B2C, 0x74D3D6))
        case .sport: Hue(0xA84B00, 0xFDEEDF, dark: (0x85420F, 0x33251A, 0xFFB574))
        case .culture: Hue(0xA32368, 0xFBE7F1, dark: (0x822856, 0x331E2A, 0xFF9CCB))
        case .nordic: Hue(0x34508F, 0xE7ECF8, dark: (0x344B80, 0x1F2536, 0xA3BBFF))
        case .world, .more: Hue(0x4A5560, 0xECEFF2, dark: (0x434D57, 0x25292D, 0xB9C4CF))
        }
    }

    var symbol: String {
        switch self {
        case .crime: "light.beacon.max.fill"
        case .weather: "cloud.sun.fill"
        case .politics: "building.columns.fill"
        case .money: "banknote.fill"
        case .health: "heart.fill"
        case .sport: "figure.run"
        case .culture: "theatermasks.fill"
        case .nordic: "globe.europe.africa.fill"
        case .world: "globe"
        case .more: "tray.full.fill"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .crime: "Crime and accidents"
        case .weather: "Weather and travel"
        case .politics: "Politics and society"
        case .money: "Money and work"
        case .health: "Health and science"
        case .sport: "Sport"
        case .culture: "Culture and people"
        case .nordic: "Nordic neighbours"
        case .world: "World"
        case .more: "More stories"
        }
    }
}

private extension View {
    func type(_ size: CGFloat, _ height: CGFloat, _ weight: Font.Weight = .regular, _ color: Color = Paper.text) -> some View {
        modifier(Typeset(font: .system(size: size, weight: weight), height: height)).foregroundStyle(color)
    }

    /// VoiceOver reads all of this before what stands beside it. It would otherwise jump between the columns.
    func readTogether() -> some View { accessibilityElement(children: .contain) }

    /// White paper with round corners on the page.
    func onCard(_ radius: CGFloat = 14) -> some View {
        background(Paper.card).clipShape(.rect(cornerRadius: radius))
            .background { RoundedRectangle(cornerRadius: radius).fill(Paper.card).shadow(color: .black.opacity(0.08), radius: 4, y: 1) }
    }
}

private struct Typeset: ViewModifier {
    let font: Font, height: CGFloat
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View { content.scaledFont(font).lineHeight(.exact(points: height * scale)) }
}

private struct Hairline: View {
    var body: some View { Rectangle().fill(Paper.line).frame(height: 1).accessibilityHidden(true) }
}

/// What belongs to the user's day, and the warnings.
private struct Panel<Content: View>: View {
    let title: LocalizedStringKey
    let symbol: String
    let hue: Hue
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: symbol).scaledFont(.system(size: 14, weight: .semibold)).accessibilityHidden(true)
                Text(title).type(16, 21, .bold, hue.ink).accessibilityAddTraits(.isHeader)
            }
            .foregroundStyle(hue.ink)
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(16)
        .background(hue.tint, in: .rect(cornerRadius: 14))
        .readTogether()
    }
}

/// A page behind the front page.
enum BriefPart: Hashable {
    case alerts
    case section(NewsSection)
}

/// The front page: lays out what `BriefScreen` holds.
struct BriefPage: View {
    static let gap: CGFloat = 20, maxWidth: CGFloat = 1141
    let screen: BriefScreen
    let runner: BriefRunner
    let open: (BriefPart) -> Void
    /// Widths that hold text grow with it, so that bigger text gives fewer columns.
    @Environment(\.textScale) private var scale

    var body: some View {
        GeometryReader { area in
            let columns = area.size.width >= 1000 * scale ? 3 : area.size.width >= 680 * scale ? 2 : 1
            let side: CGFloat = columns == 1 ? 20 : 36
            let width = min(area.size.width - 2 * side, Self.maxWidth * scale)
            let column = (width - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)
            PaperPage {
                VStack(alignment: .leading, spacing: Self.gap) {
                    header
                    top(columns, column)
                    ForEach(rows(columns), id: \.first?.id) { row in
                        // A last row that is not full is stretched, so that the page has no hole.
                        cardRow(row, isWide: row.count == 1 && columns > 1)
                    }
                    if !footnotes.isEmpty { Text(verbatim: footnotes.joined(separator: " ")).type(12, 16, .regular, Paper.tertiary) }
                }
                .frame(width: max(width, 0)).padding(.top, 14).padding(.bottom, 32).frame(maxWidth: .infinity)
            }
        }
    }

    private func rows(_ columns: Int) -> [[BriefScreen.Group]] {
        let cards = cards.dropFirst(cardsUnderLead(columns)).map(\.self)
        return stride(from: 0, to: cards.count, by: columns).map { Array(cards[$0..<min($0 + columns, cards.count)]) }
    }

    private var cards: [BriefScreen.Group] { screen.stories.filter { !$0.card.isEmpty } }
    /// With all three panels beside it, the lead would be a large empty block. The first cards then stand under it.
    private func cardsUnderLead(_ columns: Int) -> Int {
        columns > 1 && screen.alertCount > 0 && !screen.events.isEmpty && hasReminders && cards.count >= columns - 1 ? columns - 1 : 0
    }

    private func cardRow(_ row: [BriefScreen.Group], isWide: Bool = false) -> some View {
        HStack(alignment: .top, spacing: Self.gap) {
            ForEach(row) { group in SectionCard(group: group, isWide: isWide) { open(.section($0)) } }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var hasReminders: Bool { !screen.reminders.isEmpty || !screen.overdue.isEmpty }
    private var hasWarnings: Bool { screen.alertCount > 0 || !screen.alertProblems.isEmpty }
    private var hasDay: Bool { !screen.events.isEmpty || hasReminders }

    private var header: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 4) {
                Text(screen.date, format: .dateTime.weekday(.wide).day().month(.wide)).type(34, 40, .bold).accessibilityAddTraits(.isHeader)
                if !screen.glance.isEmpty { Text(verbatim: screen.glance).type(15, 21, .regular, Paper.secondary) }
                if let next = screen.nextEvent(after: context.date) {
                    Text("First up: \(next.title) at \(next.start, format: .dateTime.hour().minute())").type(15, 21, .medium, Paper.secondary).lineLimit(1)
                }
                if runner.timer.isWaitingForConnection {
                    Label("Today's brief is waiting for an internet connection.", systemImage: "wifi.exclamationmark").type(13, 19, .regular, Paper.secondary)
                }
                if let problem = runner.problem { Label(problem, systemImage: "exclamationmark.triangle").type(13, 19, .regular, Paper.secondary) }
            }
        }
    }

    @ViewBuilder private func top(_ columns: Int, _ column: CGFloat) -> some View {
        if columns == 1 {
            // A warning comes before all news, and the day after the top story.
            if hasWarnings { VStack(spacing: 12) { warnings } }
            lead(isNarrow: true)
            if hasDay { VStack(spacing: 12) { day } }
        } else if hasWarnings || hasDay {
            HStack(alignment: .top, spacing: Self.gap) {
                VStack(spacing: Self.gap) {
                    lead(isNarrow: columns == 2)
                    if cardsUnderLead(columns) > 0 { cardRow(Array(cards.prefix(cardsUnderLead(columns)))) }
                }
                VStack(spacing: 12) {
                    warnings
                    day
                }
                .frame(width: column)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else { lead(isNarrow: false) }
    }

    @ViewBuilder private func lead(isNarrow: Bool) -> some View {
        if let lead = screen.lead {
            VStack(alignment: .leading, spacing: 14) {
                SectionLink(section: lead.section, size: 14, weight: .semibold) { open(.section(lead.section)) }
                // Beside a long day, the words stand at the foot of the block.
                Spacer(minLength: 0)
                StoryButton(story: lead, size: isNarrow ? .leadNarrow : .lead)
            }
            .padding(isNarrow ? 22 : 28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(lead.section.hue.solid, in: .rect(cornerRadius: 16))
            .readTogether()
        } else {
            Text(screen.storyCount == 0 ? "No news in this brief." : "No Norwegian news in this brief.").type(18, 27, .regular, Paper.secondary)
                .padding(28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).onCard(16)
        }
    }

    @ViewBuilder private var warnings: some View {
        if screen.alertCount > 0 {
            Panel(title: "Official warnings", symbol: "exclamationmark.triangle.fill", hue: .warning) {
                if let alert = screen.alert { StoryButton(story: alert, size: .alert) }
                PageLink(title: screen.alertCount == 1 ? "All alerts" : "All \(screen.alertCount) alerts") { open(.alerts) }
            }
        }
        if !screen.alertProblems.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: "exclamationmark.circle").scaledFont(.system(size: 12)).accessibilityHidden(true)
                Text(verbatim: (screen.alertProblems + [String(localized: "There may be official warnings that are not shown.")]).joined(separator: " "))
            }
            .type(13, 18, .regular, Paper.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var day: some View {
        if !screen.events.isEmpty {
            Panel(title: "Your day", symbol: "calendar", hue: .events) {
                EntryList(entries: screen.events)
                if !hasReminders { olderReminders }
            }
        }
        if hasReminders {
            Panel(title: "Reminders", symbol: "checklist", hue: .reminders) {
                if !screen.reminders.isEmpty {
                    label("Today")
                    EntryList(entries: screen.reminders)
                }
                if !screen.overdue.isEmpty {
                    label("Overdue").padding(.top, screen.reminders.isEmpty ? 0 : 4)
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
        if let olderRemindersNote { Text(verbatim: olderRemindersNote).type(12, 16, .regular, Paper.tertiary).fixedSize(horizontal: false, vertical: true) }
    }

    private func label(_ title: LocalizedStringKey) -> some View {
        Text(title).type(12, 16, .semibold, Hue.reminders.ink).accessibilityAddTraits(.isHeader).padding(.bottom, -4)
    }

    private var footnotes: [String] {
        var notes = [screen.noAlerts, screen.hasTranslations ? String(localized: "Translated on this Mac. May contain mistakes.") : nil].compactMap(\.self)
        // These have no place of their own when there is nothing else to show there.
        if !hasDay, let olderRemindersNote { notes.append(olderRemindersNote) }
        if screen.alertCount == 0, screen.alertsLeftOut + screen.alertsElsewhere > 0 {
            notes.append(String(localized: "Warnings not shown: \(screen.alertsLeftOut) older, \(screen.alertsElsewhere) for other places."))
        }
        return notes + screen.problems
    }
}

/// The symbol and the name of a section, in white on its colour. Leads to all of its stories.
private struct SectionLink: View {
    let section: NewsSection
    let size: CGFloat
    let weight: Font.Weight
    var count: Int?
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: section.symbol).scaledFont(.system(size: size - 1, weight: .semibold)).accessibilityHidden(true)
                Text(section.title).fontWeight(weight).underline(isHovered).lineLimit(1)
                if let count {
                    Spacer(minLength: 8)
                    Text(count, format: .number).fontWeight(.semibold).monospacedDigit()
                }
            }
            .type(size, size + 5, weight, .white).contentShape(.rect)
        }
        .buttonStyle(.plain).pointerStyle(.link).onHover { isHovered = $0 }
        .accessibilityAddTraits(.isHeader).accessibilityHint("Shows all stories of this section")
    }
}

/// The first stories of a section. The whole width is used when the card stands alone in its row.
private struct SectionCard: View {
    let group: BriefScreen.Group
    let isWide: Bool
    let open: (NewsSection) -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        if case .section(let section) = group.id {
            VStack(alignment: .leading, spacing: 0) {
                SectionLink(section: section, size: 16, weight: .bold, count: group.stories.count) { open(section) }
                    .padding(.horizontal, 16).frame(minHeight: 42 * scale).background(section.hue.solid)
                if isWide {
                    HStack(alignment: .top, spacing: 0) {
                        first(section)
                        if group.card.count > 1 { rest(section).frame(maxWidth: .infinity, alignment: .topLeading) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    first(section)
                    rest(section)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).onCard()
            .readTogether()
        }
    }

    /// Alone on its card, a story takes the room that the headlines would have.
    @ViewBuilder private func first(_ section: NewsSection) -> some View {
        if let story = group.card.first {
            StoryButton(story: story, size: group.card.count == 1 ? .cardAlone : .cardFirst)
                .padding(16).frame(maxWidth: .infinity, maxHeight: isWide || group.card.count == 1 ? .infinity : nil, alignment: .topLeading)
                .background(section.hue.tint)
        }
    }

    @ViewBuilder private func rest(_ section: NewsSection) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(group.card.dropFirst()) { story in
                if story.id != group.card.dropFirst().first?.id { Hairline() }
                StoryButton(story: story, size: .headline).padding(.vertical, 12)
            }
            if group.stories.count > 1 {
                Spacer(minLength: 0)
                Hairline()
                PageLink(title: "All \(group.stories.count) stories", color: section.hue.ink) { open(section) }.padding(.vertical, 11)
            }
        }
        .padding(.horizontal, 16)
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
        .type(12, 16, .regular, Paper.tertiary)
    }
}

/// All stories of a section, or all warnings. The titles stand in one column that can be skimmed, with their texts beside them.
struct BriefPartPage: View {
    let part: BriefPart
    let screen: BriefScreen
    let goBack: () -> Void
    @Environment(\.textScale) private var scale
    /// Chosen on this page, which goes from section to section without a way back in between.
    @State private var chosen: NewsSection?

    private var section: NewsSection? {
        if let chosen { return chosen }
        if case .section(let section) = part { return section }
        return nil
    }

    var body: some View {
        GeometryReader { area in
            let side: CGFloat = area.size.width >= 680 * scale ? 36 : 20
            let width = min(area.size.width - 2 * side, BriefPage.maxWidth * scale)
            ScrollViewReader { page in
                PaperPage {
                    VStack(alignment: .leading, spacing: BriefPage.gap) {
                        if part == .alerts { alerts } else {
                            Lines {
                                Chip(title: "Front page", symbol: "chevron.left", isOpen: false, action: goBack)
                                ForEach(screen.stories) { group in
                                    if case .section(let section) = group.id {
                                        Chip(title: section.title, symbol: section.symbol, count: group.stories.count, hue: section.hue, isOpen: section == self.section) { chosen = section }
                                    }
                                }
                            }
                            .readTogether()
                            if let section, let group = screen.stories.first(where: { $0.id == .section(section) }) {
                                card(section, group.stories, isNarrow: area.size.width < 760 * scale)
                            }
                        }
                    }
                    .frame(width: max(width, 0)).padding(.top, 14).padding(.bottom, 32).frame(maxWidth: .infinity).id(Self.top)
                }
                .onChange(of: chosen) { page.scrollTo(Self.top, anchor: .top) }
                .onKeyPress(.leftArrow) { go(-1) }
                .onKeyPress(.rightArrow) { go(1) }
            }
        }
    }

    private static let top = "top"

    private func go(_ step: Int) -> KeyPress.Result {
        guard let section, let place = screen.stories.firstIndex(where: { $0.id == .section(section) }), screen.stories.indices.contains(place + step),
              case .section(let next) = screen.stories[place + step].id else { return .ignored }
        chosen = next
        return .handled
    }

    private func card(_ section: NewsSection, _ stories: [BriefScreen.Story], isNarrow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: section.symbol).scaledFont(.system(size: 22, weight: .semibold)).accessibilityHidden(true)
                Text(section.title).type(26, 32, .bold, .white)
                Spacer(minLength: 8)
                Text(stories.count, format: .number).type(18, 23, .semibold, .white).monospacedDigit()
            }
            .foregroundStyle(.white).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 24).padding(.vertical, 14).background(section.hue.solid)
            if let first = stories.first {
                StoryButton(story: first, size: .sectionFirst).frame(maxWidth: 820 * scale, alignment: .leading)
                    .padding(24).frame(maxWidth: .infinity, alignment: .leading).background(section.hue.tint)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(stories.dropFirst()) { story in
                    if story.id != stories.dropFirst().first?.id { Hairline() }
                    StoryButton(story: story, size: isNarrow ? .rowNarrow : .row).padding(.vertical, 18)
                }
            }
            .padding(.horizontal, 24)
        }
        .onCard().readTogether()
    }

    @ViewBuilder private var alerts: some View {
        Text("All alerts").type(34, 40, .bold).accessibilityAddTraits(.isHeader)
        ForEach(screen.alerts) { group in
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    group.id.title
                    Spacer(minLength: 8)
                    Text(group.stories.count, format: .number).monospacedDigit()
                }
                .type(16, 21, .bold, .white).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 16).frame(minHeight: 42 * scale).background(group.id == .cancelled ? NewsSection.more.hue.solid : Hue.warning.solid)
                ForEach(group.stories) { story in
                    if story.id != group.stories.first?.id { Hairline().padding(.horizontal, 16) }
                    StoryButton(story: story, size: .rowNarrow).padding(16)
                }
            }
            .onCard().readTogether()
        }
        AlertsLeftOut(screen: screen)
    }
}

/// The way to a section. The open one has its full colour.
private struct Chip: View {
    let title: LocalizedStringKey
    let symbol: String
    var count: Int?
    var hue = NewsSection.more.hue
    let isOpen: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).scaledFont(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
                Text(title).fontWeight(.semibold).underline(isHovered && !isOpen)
                if let count { Text(count, format: .number).monospacedDigit() }
            }
            .type(13, 18, .regular, isOpen ? .white : hue.ink).lineLimit(1)
            .padding(.horizontal, 11).padding(.vertical, 5).background(isOpen ? hue.solid : hue.tint, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).pointerStyle(.link).onHover { isHovered = $0 }
        .accessibilityAddTraits(isOpen ? .isSelected : [])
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
    var color = Paper.accent
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) { Text(title).type(13, 18, .semibold, color).underline(isHovered) }
            .buttonStyle(.plain).pointerStyle(.link).onHover { isHovered = $0 }
    }
}

/// Events with their time in front, or reminders with a circle in front and their time behind.
private struct EntryList: View {
    let entries: [BriefScreen.Entry]
    static let entriesShown = 4
    @Environment(\.textScale) private var scale
    @State private var isShowingAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(entries.prefix(isShowingAll ? .max : Self.entriesShown).enumerated()), id: \.offset) { _, entry in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    switch entry.kind {
                    case .allDay: time(Text("All day")).frame(width: 46 * scale, alignment: .leading)
                    case .at(let start): time(Text(start, format: .dateTime.hour().minute())).frame(width: 46 * scale, alignment: .leading)
                    case .today, .overdue: Image(systemName: "circle").scaledFont(.system(size: 13)).foregroundStyle(Hue.reminders.ink).accessibilityHidden(true)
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

    private func time(_ text: Text) -> some View { text.type(13, 20, .medium, Paper.secondary).monospacedDigit().lineLimit(1).fixedSize() }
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
    enum Size { case lead, leadNarrow, cardFirst, cardAlone, headline, sectionFirst, row, rowNarrow, alert }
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
        .popover(isPresented: $isOpen, arrowEdge: .bottom) { StoryDetail(story: story) }
    }

    private var title: Text { Text(verbatim: story.shown.title).underline(isHovered) }
    /// One paragraph, because only the first lines are shown.
    private var text: Text? { story.shown.text.flatMap { $0.isEmpty ? nil : Text(verbatim: $0.replacing("\n", with: " ")) } }
    private func caption(_ color: Color = Paper.tertiary) -> some View {
        Text(verbatim: story.caption).type(13, 17, .regular, color).lineLimit(1).truncationMode(.middle)
    }

    @ViewBuilder private var content: some View {
        switch size {
        case .lead, .leadNarrow:
            let isNarrow = size == .leadNarrow
            VStack(alignment: .leading, spacing: 0) {
                title.type(isNarrow ? 28 : 36, isNarrow ? 34 : 42, .bold, .white).lineLimit(4)
                    // Without this, a title of two lines was cut off after the first one.
                    .fixedSize(horizontal: false, vertical: true)
                text?.type(isNarrow ? 16 : 18, isNarrow ? 24 : 27, .regular, .white).lineLimit(3).frame(maxWidth: 680 * scale, alignment: .leading).padding(.top, 12)
                caption(.white).padding(.top, 12)
            }
        case .cardFirst, .cardAlone:
            VStack(alignment: .leading, spacing: 0) {
                title.type(20, 26, .bold).lineLimit(3)
                text?.type(15, 22, .regular, Paper.secondary).lineLimit(size == .cardAlone ? 6 : 2).padding(.top, 6)
                caption().padding(.top, 8)
            }
        case .headline:
            VStack(alignment: .leading, spacing: 4) {
                title.type(16, 22, .semibold).lineLimit(2)
                caption()
            }
        case .sectionFirst:
            VStack(alignment: .leading, spacing: 0) {
                title.type(28, 35, .bold).fixedSize(horizontal: false, vertical: true)
                text?.type(18, 27, .regular, Paper.secondary).lineLimit(6).padding(.top, 8)
                caption().padding(.top, 10)
            }
        case .row where text != nil:
            Beside {
                VStack(alignment: .leading, spacing: 5) {
                    title.type(18, 25, .bold)
                    caption()
                }
                text?.type(16, 24, .regular, Paper.secondary).lineLimit(5)
            }
        case .row, .rowNarrow:
            VStack(alignment: .leading, spacing: 5) {
                title.type(18, 25, .bold)
                text?.type(16, 24, .regular, Paper.secondary).lineLimit(5)
                caption()
            }
        case .alert:
            VStack(alignment: .leading, spacing: 4) {
                // The publisher's name in front takes room that the warning needs. It is in the caption of the whole text.
                Text(verbatim: story.shown.title.replacing(#/^\p{Lu}{2,5}: /#, with: "")).underline(isHovered).type(16, 21, .semibold).lineLimit(3)
                text?.type(14, 20, .regular, Paper.secondary).lineLimit(2)
            }
        }
    }
}

/// A title and its text in two columns, 5 to 6, that are the same in every row.
private struct Beside: Layout {
    private static let gap: CGFloat = 32

    private func proposals(_ width: CGFloat) -> [ProposedViewSize] {
        let room = max(width - Self.gap, 0)
        return [.init(width: room * 5 / 11, height: nil), .init(width: room * 6 / 11, height: nil)]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: .init(width: 800, height: 0)).width
        return CGSize(width: width, height: zip(subviews, proposals(width)).map { $0.sizeThatFits($1).height }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (view, size) in zip(subviews, proposals(bounds.width)) {
            view.place(at: .init(x: x, y: bounds.minY), proposal: size)
            x += (size.width ?? 0) + Self.gap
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
                Text(verbatim: words.title).type(20, 25, .semibold).accessibilityAddTraits(.isHeader)
                if let text = words.text { Text(verbatim: text).type(14, 21) }
                // A wrong word in a warning can be dangerous, so it never stands alone.
                if isTranslated && story.isWarning {
                    Text("Machine translation, can be wrong. The original:").type(12, 16, .regular, Paper.tertiary)
                    Text(verbatim: [story.original.title, story.original.text].compactMap(\.self).joined(separator: "\n")).type(13, 19, .regular, Paper.secondary)
                }
                Text(verbatim: story.ownCaption).type(12, 16, .regular, Paper.tertiary)
                HStack(spacing: 16) {
                    if let link = story.link { CopyLink(link: link) }
                    if story.translation == .translated {
                        PageLink(title: isShowingOriginal ? "Show translation" : "Show original") { isShowingOriginal.toggle() }
                    }
                }
                ForEach(Array(story.others.enumerated()), id: \.offset) { _, other in
                    Hairline()
                    Text("Also in \(other.name)").type(12, 16, .semibold, Paper.secondary)
                    Text(verbatim: [other.title, other.text].compactMap(\.self).joined(separator: "\n")).type(13, 19)
                    if let link = other.link { CopyLink(link: link) }
                }
                if !story.more.isEmpty {
                    Hairline()
                    Text("More on this").type(17, 22, .semibold).accessibilityAddTraits(.isHeader)
                    ForEach(story.more) { report in
                        let words = isShowingOriginal ? report.original : report.shown
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: words.title).type(14, 19, .semibold)
                            if let text = words.text { Text(verbatim: text).type(13, 19) }
                            Text(verbatim: report.caption).type(12, 16, .regular, Paper.tertiary)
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
        .background { Paper.card.ignoresSafeArea() }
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
        return [country?.name, source, age].compactMap(\.self).joined(separator: " · ")
    }
}

private extension BriefScreen.Group.Heading {
    var title: Text {
        switch self {
        case .onLand: Text("On land")
        case .atSea: Text("At sea")
        case .cancelled: Text("Cancelled")
        case .section(let section): Text(section.title)
        }
    }
}

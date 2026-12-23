import AssistantCore
import SwiftUI

/// The width in which text is easy to read.
private let columnWidth: CGFloat = 640

/// The first screen: today, warnings on land, and a few news stories. Everything else is one click away.
struct BriefPage: View {
    let brief: Brief
    let runner: BriefRunner

    var body: some View {
        let overview = BriefOverview(brief)
        Column {
            VStack(alignment: .leading, spacing: 6) {
                Text(brief.date, format: .dateTime.weekday(.wide).day().month(.wide)).font(.largeTitle).bold()
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: summary(overview)).font(.title3).foregroundStyle(.secondary)
                notes
            }
            if !brief.events.isEmpty || !brief.reminders.isEmpty { TodayView(brief: brief) }
            if !overview.warnings.all.isEmpty { WarningsView(brief: brief, overview: overview, language: runner.language) }
            ForEach(overview.news, id: \.section) { part in
                VStack(alignment: .leading, spacing: 18) {
                    SectionTitle(section: part.section, count: part.section == .latest ? nil : part.all.count, shown: part.shown.count)
                    ForEach(part.shown, id: \.self) { StoryView(line: brief.news[$0], date: brief.date, language: runner.language) }
                }
            }
            if !overview.sources.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("All news").font(.title2).bold().padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                    ForEach(overview.topics + overview.sources, id: \.section) { part in
                        NavigationLink(value: part.section) {
                            HStack {
                                part.section.title
                                Spacer()
                                Text(part.all.count, format: .number).foregroundStyle(.secondary).monospacedDigit()
                                Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
                            }
                            .padding(.vertical, 6)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if let footnote { Text(verbatim: footnote).font(.callout).foregroundStyle(.secondary) }
        }
        .navigationSubtitle(Text("Updated at \(brief.date, format: .dateTime.hour().minute())"))
    }

    @ViewBuilder private var notes: some View {
        if runner.timer.isWaitingForConnection {
            Label("Today's brief is waiting for an internet connection.", systemImage: "wifi.exclamationmark").padding(.top, 6)
        }
        if let problem = runner.problem { Label(problem, systemImage: "exclamationmark.triangle").padding(.top, 6) }
    }

    private func summary(_ overview: BriefOverview) -> String {
        func count(_ number: Int, _ one: String, _ many: String) -> String? { number == 0 ? nil : number == 1 ? one : many }
        let atSea = overview.warningsAtSea
        let parts = [
            count(brief.events.count, String(localized: "1 event"), String(localized: "\(brief.events.count) events")),
            count(brief.reminders.count, String(localized: "1 reminder"), String(localized: "\(brief.reminders.count) reminders")),
            count(overview.warningsOnLand, String(localized: "1 warning on land"), String(localized: "\(overview.warningsOnLand) warnings on land")),
            count(atSea, String(localized: "1 at sea"), String(localized: "\(atSea) at sea")),
        ].compactMap(\.self)
        return parts.isEmpty ? String(localized: "Nothing planned for today") : parts.joined(separator: ", ")
    }

    /// What is missing from this brief.
    private var footnote: String? {
        let older = brief.warningsLeftOut.map { String(localized: "\($0) older or further official warnings are not shown. Check met.no and varsom.no.") }
        let lines = brief.problems + [older].compactMap(\.self)
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }
}

/// All stories of one topic or source.
struct SectionPage: View {
    let brief: Brief
    let section: NewsSection
    let language: NewsLanguage

    var body: some View {
        Column {
            section.title.font(.largeTitle).bold().accessibilityAddTraits(.isHeader)
            if let part = BriefOverview(brief).part(section) {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(part.all, id: \.self) { StoryView(line: brief.news[$0], date: brief.date, language: language) }
                }
            }
        }
    }
}

private struct Column<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) { content }
                .frame(maxWidth: columnWidth, alignment: .leading)
                .padding(.horizontal, 32).padding(.top, 12).padding(.bottom, 40)
                .frame(maxWidth: .infinity)
        }
        // Takes the first keyboard focus, so that the arrow keys scroll and no link looks selected.
        .focusable().focusEffectDisabled()
        .background(Color(nsColor: .textBackgroundColor))
    }
}

private struct SectionTitle: View {
    let section: NewsSection
    /// Nil when there is no page with more.
    let count: Int?
    let shown: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            section.title.font(.title2).bold().accessibilityAddTraits(.isHeader)
            Spacer()
            if let count, count > shown {
                NavigationLink(value: section) { Text("Show all \(count)") }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
    }
}

private struct TodayView: View {
    let brief: Brief
    static let remindersShown = 5
    @State private var isShowingAll = false

    var body: some View {
        // The same reminder several times is one line.
        let reminders = brief.reminders.reduce(into: [(reminder: Brief.Reminder, count: Int)]()) { found, reminder in
            if let index = found.firstIndex(where: { $0.reminder.title == reminder.title && $0.reminder.isOverdue == reminder.isOverdue }) {
                found[index].count += 1
            } else { found.append((reminder, 1)) }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Today").font(.title2).bold().accessibilityAddTraits(.isHeader)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(Array(brief.events.enumerated()), id: \.offset) { _, event in
                    GridRow {
                        Group {
                            if event.isAllDay { Text("All day") } else { Text(event.start, format: .dateTime.hour().minute()).monospacedDigit() }
                        }
                        .foregroundStyle(.secondary)
                        Text(verbatim: event.title.showingHiddenCharacters)
                    }
                }
                ForEach(Array(reminders.prefix(isShowingAll ? .max : Self.remindersShown).enumerated()), id: \.offset) { _, item in
                    GridRow {
                        Text(item.reminder.isOverdue ? "Overdue" : "To do").foregroundStyle(.secondary)
                        Text(verbatim: item.reminder.title.showingHiddenCharacters + (item.count > 1 ? " ×\(item.count)" : ""))
                    }
                }
            }
            .font(.title3)
            if reminders.count > Self.remindersShown && !isShowingAll {
                Button("Show all \(reminders.count)") { isShowingAll = true }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .textSelection(.enabled)
    }
}

private struct WarningsView: View {
    let brief: Brief
    let overview: BriefOverview
    let language: NewsLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SectionTitle(section: .warnings, count: overview.warnings.all.count, shown: overview.warnings.shown.count)
            if overview.warnings.shown.isEmpty { Text("None on land.").font(.title3).foregroundStyle(.secondary) }
            ForEach(overview.warnings.shown, id: \.self) { StoryView(line: brief.news[$0], date: brief.date, language: language) }
        }
    }
}

/// A headline, one line of text and the source. A click shows the whole text, the original and the link.
struct StoryView: View {
    let line: NewsLine
    let date: Date
    let language: NewsLanguage
    @State private var isOpen = false
    @State private var isShowingOriginal = false
    /// The age when the brief was made, so that it stays true while the window is open.
    private static let age = RelativeDateTimeFormatter()

    private var translation: TranslatedText? { language == .english && line.isNorwegian == true ? line.english : nil }

    var body: some View {
        let isTranslated = translation?.title != nil && !isShowingOriginal
        VStack(alignment: .leading, spacing: 4) {
            Button { isOpen.toggle() } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: isTranslated ? translation?.title ?? line.title : line.title)
                        .font(.title3).fontWeight(.semibold).lineLimit(isOpen ? nil : 2)
                    if let text = isTranslated ? translation?.text : line.text {
                        Text(verbatim: isOpen ? text : text.replacing("\n", with: " "))
                            .lineLimit(isOpen ? nil : 1)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Shows less" : "Shows the whole text")
            Text(verbatim: caption(isTranslated)).font(.callout).foregroundStyle(.secondary)
            if isOpen {
                // A wrong word in a warning can be dangerous, so it never stands alone.
                if isTranslated && line.topic == .officialWarnings {
                    Text(verbatim: [line.title, line.text].compactMap(\.self).joined(separator: "\n")).italic().padding(.vertical, 2)
                }
                HStack(spacing: 14) {
                    if translation?.title != nil {
                        Button(isShowingOriginal ? "Show translation" : "Show original") { isShowingOriginal.toggle() }.buttonStyle(.link)
                    }
                    if let link = line.link {
                        HStack(spacing: 4) {
                            Text(verbatim: link.host() ?? "").help(Text(verbatim: link.absoluteString))
                            CopyButton(title: "Copy link", text: link.absoluteString)
                        }
                        .foregroundStyle(.secondary)
                    }
                }
                .font(.callout).padding(.top, 2)
            }
        }
    }

    private func caption(_ isTranslated: Bool) -> String {
        var parts = [([line.source] + (line.alsoIn ?? [])).map { $0.replacing(#/ \(.*\)$/#, with: "") }.formatted(.list(type: .and))]
        if let published = line.date, published < date { parts.append(Self.age.localizedString(for: published, relativeTo: date)) }
        if isTranslated {
            parts.append(line.topic == .officialWarnings ? String(localized: "Machine translation, can be wrong") : String(localized: "Translated"))
        }
        else if language == .english && line.isNorwegian == true { parts.append(String(localized: "Original")) }
        return parts.joined(separator: " · ")
    }
}

private extension NewsSection {
    var title: Text {
        switch self {
        case .warnings: Text("Official warnings")
        case .severalSources: Text("In several sources")
        case .latest: Text("Latest")
        case .topic(let topic): Text(topic.title)
        case .source(let name): Text(verbatim: name)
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

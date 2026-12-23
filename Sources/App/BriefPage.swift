import AssistantCore
import SwiftUI

/// The width in which text is easy to read.
private let columnWidth: CGFloat = 640

/// Lays out what `BriefScreen` holds: today, warnings on land, and a few news stories. Everything else is one click away.
struct BriefPage: View {
    let screen: BriefScreen
    let runner: BriefRunner

    var body: some View {
        Column {
            VStack(alignment: .leading, spacing: 6) {
                Text(screen.date, format: .dateTime.weekday(.wide).day().month(.wide)).font(.largeTitle).bold()
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: summary).font(.title3).foregroundStyle(.secondary)
                notes
            }
            if !screen.entries.isEmpty { TodayView(entries: screen.entries) }
            if !screen.allAlerts.isEmpty {
                VStack(alignment: .leading, spacing: 18) {
                    SectionTitle(section: .warnings, count: screen.allAlerts.count, shown: screen.topAlerts.count)
                    if screen.topAlerts.isEmpty { Text("None on land.").font(.title3).foregroundStyle(.secondary) }
                    ForEach(screen.topAlerts) { StoryView(story: $0) }
                }
            }
            ForEach(screen.news, id: \.section) { group in
                VStack(alignment: .leading, spacing: 18) {
                    SectionTitle(section: group.section, count: group.section == .latest ? nil : group.total, shown: group.stories.count)
                    ForEach(group.stories) { StoryView(story: $0) }
                }
            }
            if !screen.bySource.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("All news").font(.title2).bold().padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                    ForEach(screen.byTopic + screen.bySource, id: \.section) { group in
                        NavigationLink(value: group.section) {
                            HStack {
                                group.section.title
                                Spacer()
                                Text(group.total, format: .number).foregroundStyle(.secondary).monospacedDigit()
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
        .navigationSubtitle(Text("Updated at \(screen.date, format: .dateTime.hour().minute())"))
    }

    @ViewBuilder private var notes: some View {
        if runner.timer.isWaitingForConnection {
            Label("Today's brief is waiting for an internet connection.", systemImage: "wifi.exclamationmark").padding(.top, 6)
        }
        if let problem = runner.problem { Label(problem, systemImage: "exclamationmark.triangle").padding(.top, 6) }
    }

    private var summary: String {
        func count(_ number: Int, _ one: String, _ many: String) -> String? { number == 0 ? nil : number == 1 ? one : many }
        let parts = [
            count(screen.eventCount, String(localized: "1 event"), String(localized: "\(screen.eventCount) events")),
            count(screen.reminderCount, String(localized: "1 reminder"), String(localized: "\(screen.reminderCount) reminders")),
            count(screen.alertsOnLand, String(localized: "1 warning on land"), String(localized: "\(screen.alertsOnLand) warnings on land")),
            count(screen.alertsAtSea, String(localized: "1 at sea"), String(localized: "\(screen.alertsAtSea) at sea")),
        ].compactMap(\.self)
        return parts.isEmpty ? String(localized: "Nothing planned for today") : parts.joined(separator: ", ")
    }

    /// What is missing from this brief.
    private var footnote: String? {
        let older = screen.alertsLeftOut == 0 ? nil : String(localized: "\(screen.alertsLeftOut) older or further official warnings are not shown. Check met.no and varsom.no.")
        let lines = screen.problems + [older].compactMap(\.self)
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }
}

/// All stories of one topic or source.
struct SectionPage: View {
    let section: NewsSection
    let stories: [BriefScreen.Story]

    var body: some View {
        Column {
            section.title.font(.largeTitle).bold().accessibilityAddTraits(.isHeader)
            LazyVStack(alignment: .leading, spacing: 20) { ForEach(stories) { StoryView(story: $0) } }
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
    let entries: [BriefScreen.Entry]
    static let entriesShown = 8
    @State private var isShowingAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Today").font(.title2).bold().accessibilityAddTraits(.isHeader)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(Array(entries.prefix(isShowingAll ? .max : Self.entriesShown).enumerated()), id: \.offset) { _, entry in
                    GridRow {
                        Group {
                            switch entry.kind {
                            case .allDay: Text("All day")
                            case .at(let start): Text(start, format: .dateTime.hour().minute()).monospacedDigit()
                            case .reminder(let isOverdue): Text(isOverdue ? "Overdue" : "To do")
                            }
                        }
                        .foregroundStyle(.secondary)
                        Text(verbatim: entry.title + (entry.count > 1 ? " ×\(entry.count)" : ""))
                    }
                }
            }
            .font(.title3)
            if entries.count > Self.entriesShown && !isShowingAll {
                Button("Show all \(entries.count)") { isShowingAll = true }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .textSelection(.enabled)
    }
}

/// A headline, one line of text and the source. A click shows the whole text, the original and the link.
struct StoryView: View {
    let story: BriefScreen.Story
    @State private var isOpen = false
    @State private var isShowingOriginal = false

    var body: some View {
        let isTranslated = story.translation == .translated && !isShowingOriginal
        let words = isTranslated ? story.shown : story.original
        VStack(alignment: .leading, spacing: 4) {
            Button { isOpen.toggle() } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: words.title)
                        .font(.title3).fontWeight(.semibold).lineLimit(isOpen ? nil : 2)
                    if let text = words.text {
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
                if isTranslated && story.isWarning {
                    Text(verbatim: [story.original.title, story.original.text].compactMap(\.self).joined(separator: "\n")).italic().padding(.vertical, 2)
                }
                HStack(spacing: 14) {
                    if story.translation == .translated {
                        Button(isShowingOriginal ? "Show translation" : "Show original") { isShowingOriginal.toggle() }.buttonStyle(.link)
                    }
                    if let link = story.link {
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
        var parts = [story.sources.map { $0.replacing(#/ \(.*\)$/#, with: "") }.formatted(.list(type: .and))]
        if let age = story.age { parts.append(age) }
        if isTranslated {
            parts.append(story.isWarning ? String(localized: "Machine translation, can be wrong") : String(localized: "Translated"))
        } else if story.translation != .notNeeded { parts.append(String(localized: "Original")) }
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

import AssistantCore
import SwiftUI

struct BriefView: View {
    let runner: BriefRunner
    @State private var isChoosing = false

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: runner.schedule.hour, minute: runner.schedule.minute, second: 0, of: .now) ?? .now
        } set: {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
            runner.set(isOn: runner.schedule.isOn, hour: parts.hour ?? 8, minute: parts.minute ?? 0)
        }
    }

    private var isOn: Binding<Bool> {
        Binding { runner.schedule.isOn } set: {
            runner.set(isOn: $0, hour: runner.schedule.hour, minute: runner.schedule.minute)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle("Make a brief every day at", isOn: isOn)
                    DatePicker("Time", selection: time, displayedComponents: .hourAndMinute).labelsHidden()
                    Spacer()
                    if runner.isRunning { ProgressView().controlSize(.small) }
                    Button("Sources…") { isChoosing = true }
                    Button("Run Now") { runner.runNow() }.disabled(!runner.schedule.isOn || runner.isRunning)
                }
                Text("When this is on, the app connects to the news sources you chose, and sometimes to their article pages. Your events and reminders stay on this Mac. The app has to be open at that time.")
                    .font(.callout).foregroundStyle(.secondary)
                if runner.contents.chosen.isEmpty {
                    Label("No news sources chosen.", systemImage: "newspaper").font(.callout)
                }
                if runner.schedule.isOn && !runner.canNotify {
                    Label("Notifications are off for this app. You can allow them in System Settings > Notifications.",
                          systemImage: "bell.slash").font(.callout)
                }
                if let problem = runner.problem { Label(problem, systemImage: "exclamationmark.triangle") }
            }
            .padding()
            Divider()
            if let brief = runner.contents.latest {
                ScrollView { BriefContent(brief: brief).padding().frame(maxWidth: .infinity, alignment: .leading) }
            } else {
                ContentUnavailableView("No brief yet", systemImage: "sun.horizon")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 460, minHeight: 360)
        .task(id: runner.schedule) { await runner.checkNotifications() }
        .sheet(isPresented: $isChoosing) { SourcesView(runner: runner) }
    }
}

struct SourcesView: View {
    let runner: BriefRunner
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section("Added by you") {
                    ForEach(runner.contents.added) { source in
                        HStack {
                            row(source)
                            Button("Remove \(source.name)", systemImage: "minus.circle") { runner.remove(source) }
                                .labelStyle(.iconOnly).buttonStyle(.borderless)
                        }
                    }
                    HStack {
                        TextField("Feed address", text: $address, prompt: Text(verbatim: "https://example.com/feed"))
                            .onSubmit(add)
                        Button("Add", action: add).disabled(address.isEmpty || runner.isRunning || !runner.schedule.isOn)
                    }
                    if !runner.schedule.isOn {
                        Text("Turn the brief on to add a feed: the app has to connect to it once.").foregroundStyle(.secondary)
                    } else if let failure {
                        Label { Text(verbatim: failure) } icon: { Image(systemName: "exclamationmark.triangle") }
                    }
                }
                Section("International") { ForEach(BriefSource.international, content: row) }
                Section("Norwegian") { ForEach(BriefSource.norwegian, content: row) }
                Section("Norwegian official warnings") { ForEach(BriefSource.warnings, content: row) }
                Section("Norwegian public services") { ForEach(BriefSource.publicServices, content: row) }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding()
        }
        .frame(width: 460, height: 560)
    }

    private func row(_ source: BriefSource) -> some View {
        Toggle(isOn: Binding { runner.contents.chosen.contains(source.url) } set: { runner.setChosen(source, $0) }) {
            Text(verbatim: source.name)
            Text(verbatim: source.url.host() ?? "")
        }
        .toggleStyle(.checkbox)
    }

    private func add() {
        guard !address.isEmpty, runner.schedule.isOn else { return }
        failure = nil
        Task {
            failure = await runner.add(address)
            if failure == nil { address = "" }
        }
    }
}

struct BriefContent: View {
    let brief: Brief

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(brief.date, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute()).font(.title2).bold()
            ForEach(brief.problems, id: \.self) { problem in
                Label { Text(verbatim: problem) } icon: { Image(systemName: "exclamationmark.triangle") }.foregroundStyle(.secondary)
            }
            header("Today's events")
            if brief.events.isEmpty { Text("Nothing today.").foregroundStyle(.secondary) }
            ForEach(Array(brief.events.enumerated()), id: \.offset) { _, event in
                HStack(alignment: .firstTextBaseline) {
                    if event.isAllDay { Text("All day").foregroundStyle(.secondary) } else {
                        Text(event.start, format: .dateTime.hour().minute()).foregroundStyle(.secondary)
                    }
                    Text(verbatim: event.title.showingHiddenCharacters)
                }
            }
            header("Reminders")
            if brief.reminders.isEmpty { Text("Nothing due today.").foregroundStyle(.secondary) }
            ForEach(Array(brief.reminders.enumerated()), id: \.offset) { _, reminder in
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: reminder.title.showingHiddenCharacters)
                    if reminder.isOverdue { Text("Overdue").foregroundStyle(.red) }
                }
            }
            NewsSections(brief: brief)
        }
        .textSelection(.enabled)
    }

    private func header(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.headline).padding(.top, 4).accessibilityAddTraits(.isHeader)
    }
}

private struct NewsSections: View {
    let brief: Brief
    static let warningsShown = 3

    var body: some View {
        let warnings = brief.news.filter { $0.topic == .officialWarnings }
        let others = brief.news.filter { $0.topic == nil }
        if !warnings.isEmpty {
            Text("Official warnings").font(.headline).padding(.top, 4).accessibilityAddTraits(.isHeader)
            NewsLines(lines: Array(warnings.prefix(Self.warningsShown)))
            if warnings.count > Self.warningsShown {
                NewsGroup(title: Text("More warnings"), lines: Array(warnings.dropFirst(Self.warningsShown)), isOpen: false)
            }
        }
        Text("News").font(.headline).padding(.top, 4).accessibilityAddTraits(.isHeader)
        Text("Norwegian news is grouped by the words in it, and an item can be in the wrong group. The app doesn't judge what matters to you.")
            .font(.callout).foregroundStyle(.secondary)
        ForEach(NewsTopic.allCases.filter { $0 != .officialWarnings }, id: \.self) { topic in
            let lines = brief.news.filter { $0.topic == topic }
            if !lines.isEmpty { NewsGroup(title: Text(topic.title), lines: lines, isOpen: true) }
        }
        ForEach(others.map(\.source).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }, id: \.self) { source in
            NewsGroup(title: Text("Other news from \(source)"), lines: others.filter { $0.source == source }, isOpen: false)
        }
        if let quiet = brief.quiet, !quiet.isEmpty {
            Text("Nothing new from: \(quiet.formatted())").font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct NewsGroup: View {
    let title: Text
    let lines: [NewsLine]
    @State var isOpen: Bool

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            NewsLines(lines: lines).padding(.top, 6).frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            HStack {
                title.bold()
                Text(lines.count, format: .number).foregroundStyle(.secondary)
            }
        }
    }
}

private struct NewsLines: View {
    let lines: [NewsLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: line.title).bold()
                    if let text = line.text { Text(verbatim: text) }
                    Text(verbatim: ([line.source] + (line.alsoIn ?? [])).formatted(.list(type: .and))).font(.caption).foregroundStyle(.secondary)
                    if let link = line.link { Text(verbatim: link.absoluteString).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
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

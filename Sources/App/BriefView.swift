import AssistantCore
import SwiftUI

struct BriefView: View {
    let runner: BriefRunner
    @State private var isShowingSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    if let brief = runner.contents.latest {
                        Text(brief.date, format: .dateTime.weekday(.wide).day().month(.wide)).font(.title2).bold()
                            .accessibilityAddTraits(.isHeader)
                        Text("Updated \(brief.date, format: .relative(presentation: .named))")
                            .foregroundStyle(.secondary).help(Text(brief.date, format: .dateTime))
                    }
                    schedule
                }
                Spacer()
                if runner.isRunning { ProgressView().controlSize(.small) }
                Button("Settings…") { isShowingSettings = true }
                Button("Run Now", systemImage: "arrow.clockwise") { runner.runNow() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!runner.schedule.isOn || runner.isRunning)
                    .help(runner.schedule.isOn ? "Make a new brief now" : "Turn the brief on in Settings first")
            }
            .padding()
            if runner.timer.isWaitingForConnection {
                Label("Today's brief is waiting for an internet connection.", systemImage: "wifi.exclamationmark").padding([.horizontal, .bottom])
            }
            if let problem = runner.problem {
                Label(problem, systemImage: "exclamationmark.triangle").padding([.horizontal, .bottom])
            }
            Divider()
            if let brief = runner.contents.latest {
                ScrollView { BriefContent(brief: brief).padding().frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity) }
            } else if runner.schedule.isOn {
                ContentUnavailableView {
                    Label("No brief yet", systemImage: "sun.horizon")
                } description: {
                    Text("It will be made at the time you chose. You can also make one now.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("Start your day with a brief", systemImage: "sun.horizon")
                } description: {
                    Text("Today's events, reminders that are due, and news from the sources you choose, once a day. It is off, and the app does not use the network until you turn it on.")
                } actions: {
                    Button("Set Up…") { isShowingSettings = true }.buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 480, minHeight: 380)
        .task(id: runner.schedule) { await runner.checkNotifications() }
        .sheet(isPresented: $isShowingSettings) { BriefSettingsView(runner: runner) }
    }

    private var schedule: some View {
        Group {
            if runner.schedule.isOn {
                Text("Every day at \(runner.schedule.timeToday, format: .dateTime.hour().minute())")
            } else {
                Text("The daily brief is off.")
            }
        }
        .foregroundStyle(.secondary)
    }
}

private extension BriefSchedule {
    var timeToday: Date { Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now }
}

/// Everything that can be changed about the brief, in one place.
struct BriefSettingsView: View {
    let runner: BriefRunner
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var failure: String?

    private var time: Binding<Date> {
        Binding { runner.schedule.timeToday } set: {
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
            Form {
                Section {
                    Toggle("Make a brief every day", isOn: isOn)
                    DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                    OpenAtLoginSwitch()
                    if runner.schedule.isOn && !runner.canNotify {
                        Label("Notifications are off for this app. You can allow them in System Settings > Notifications.",
                              systemImage: "bell.slash").foregroundStyle(.secondary)
                    }
                    if runner.contents.chosen.isEmpty {
                        Label("No news sources chosen.", systemImage: "newspaper").foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Daily brief")
                } footer: {
                    Text("When this is on, the app connects to the news sources you chose, and sometimes to their article pages. Your events and reminders stay on this Mac. If the app is closed or the Mac is off at that time, the brief is made once when the app opens later that day.")
                        .foregroundStyle(.secondary)
                }
                Section("Added by you") {
                    ForEach(runner.contents.added) { source in
                        HStack {
                            row(source)
                            Button(String(localized: "Remove \(source.name)"), systemImage: "minus.circle") { runner.remove(source) }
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
        .frame(width: 480, height: 580)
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
            ForEach(brief.problems, id: \.self) { problem in
                Label { Text(verbatim: problem) } icon: { Image(systemName: "exclamationmark.triangle") }.foregroundStyle(.secondary)
            }
            BriefHeader(title: "Today's events", symbol: "calendar")
            if brief.events.isEmpty { Text("Nothing today.").foregroundStyle(.secondary) }
            ForEach(Array(brief.events.enumerated()), id: \.offset) { _, event in
                HStack(alignment: .firstTextBaseline) {
                    if event.isAllDay { Text("All day").foregroundStyle(.secondary) } else {
                        Text(event.start, format: .dateTime.hour().minute()).foregroundStyle(.secondary)
                    }
                    Text(verbatim: event.title.showingHiddenCharacters)
                }
            }
            BriefHeader(title: "Reminders", symbol: "checklist")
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
}

private struct BriefHeader: View {
    let title: LocalizedStringKey
    let symbol: String
    var color = Color.accentColor

    var body: some View {
        Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(color) }
            .font(.title3).fontWeight(.semibold).padding(.top, 12).accessibilityAddTraits(.isHeader)
    }
}

private struct NewsSections: View {
    let brief: Brief
    static let warningsShown = 3

    var body: some View {
        let warnings = brief.news.filter { $0.topic == .officialWarnings }
        let others = brief.news.filter { $0.topic == nil }
        if !warnings.isEmpty {
            BriefHeader(title: "Official warnings", symbol: "exclamationmark.triangle.fill", color: .orange)
            NewsLines(lines: Array(warnings.prefix(Self.warningsShown)))
            if warnings.count > Self.warningsShown {
                NewsGroup(title: Text("More warnings"), symbol: "exclamationmark.triangle", lines: Array(warnings.dropFirst(Self.warningsShown)), isOpen: false)
            }
        }
        if let count = brief.warningsLeftOut {
            Text("\(count) official warnings are not shown here, because they are older than 3 days or there are too many. Check met.no and varsom.no.")
                .font(.callout).foregroundStyle(.secondary)
        }
        BriefHeader(title: "News", symbol: "newspaper")
        Text("Norwegian news is grouped by the words in it, and an item can be in the wrong group. The app doesn't judge what matters to you.")
            .font(.callout).foregroundStyle(.secondary)
        ForEach(NewsTopic.allCases.filter { $0 != .officialWarnings }, id: \.self) { topic in
            let lines = brief.news.filter { $0.topic == topic }
            if !lines.isEmpty { NewsGroup(title: Text(topic.title), symbol: topic.symbol, lines: lines, isOpen: true) }
        }
        ForEach(others.map(\.source).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }, id: \.self) { source in
            NewsGroup(title: Text(verbatim: String(localized: "Other news from \(source)")), symbol: "list.bullet", lines: others.filter { $0.source == source }, isOpen: false)
        }
        if let quiet = brief.quiet, !quiet.isEmpty {
            Text(verbatim: String(localized: "Nothing new from: \(quiet.formatted())")).font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct NewsGroup: View {
    let title: Text
    let symbol: String
    let lines: [NewsLine]
    @State var isOpen: Bool

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            NewsLines(lines: lines).padding(.top, 6).frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            HStack {
                Label { title.bold() } icon: { Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 20) }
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
                    HStack(spacing: 6) {
                        Text(verbatim: ([line.source] + (line.alsoIn ?? [])).formatted(.list(type: .and)))
                        if let link = line.link {
                            Text(verbatim: "·").accessibilityHidden(true)
                            Text(verbatim: link.host() ?? "").help(Text(verbatim: link.absoluteString))
                            CopyButton(title: "Copy link", text: link.absoluteString)
                        }
                    }
                    .font(.callout).foregroundStyle(.secondary)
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

    var symbol: String {
        switch self {
        case .officialWarnings: "exclamationmark.triangle.fill"
        case .weatherAndSafety: "cloud.sun"
        case .transport: "tram"
        case .pricesAndInterest: "percent"
        case .taxAndBenefits: "building.columns"
        case .powerAndEnergy: "bolt"
        case .health: "cross.case"
        case .lawAndServices: "checkmark.shield"
        case .workAndSchool: "graduationcap"
        }
    }
}

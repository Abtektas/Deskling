import AssistantCore
import SwiftUI
import Translation

struct BriefView: View {
    let runner: BriefRunner
    @State private var isShowingSettings = false
    @State private var path: [BriefPart] = []
    @Environment(\.appearsActive) private var isActive

    var body: some View {
        let screen = runner.contents.latest.map { BriefScreen($0, language: runner.language, area: runner.area, translatesNRK: runner.translatesNRK) }
        NavigationStack(path: $path) {
            Group {
                if let screen {
                    BriefPage(screen: screen, runner: runner) { path = [$0] }
                } else {
                    BriefStart(isOn: runner.schedule.isOn) { isShowingSettings = true }
                }
            }
            .navigationDestination(for: BriefPart.self) { part in
                if let screen { BriefPartPage(part: part, screen: screen) { path = [] }.navigationTitle("Morning Brief") }
            }
            .navigationTitle("Morning Brief")
        }
        .toolbar {
            ToolbarSpacer(.flexible, placement: .primaryAction)
            if let screen {
                ToolbarItem(placement: .primaryAction) {
                    Text("Updated \(screen.date, format: .dateTime.hour().minute())").scaledFont(.system(size: 12)).foregroundStyle(Paper.tertiary).padding(.horizontal, 6)
                }
                .sharedBackgroundVisibility(.hidden)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if runner.isRunning { ProgressView().controlSize(.small).padding(.horizontal, 6) } else {
                    Button("Run Now", systemImage: "arrow.clockwise") {
                        path = []
                        runner.runNow()
                    }
                    .disabled(!runner.schedule.isOn)
                    .help(runner.schedule.isOn ? "Make a new brief now" : "Turn the brief on in Settings first")
                }
                Button("Settings…", systemImage: "gearshape") { isShowingSettings = true }.help("Settings…")
            }
        }
        .task(id: runner.contents.latest?.date) { await runner.readDay() }
        .onChange(of: isActive ? runner.contents.latest?.date : nil, initial: true) { _, shown in if shown != nil { runner.markRead() } }
        .task(id: runner.schedule) { await runner.checkNotifications() }
        .sheet(isPresented: $isShowingSettings) { BriefSettingsView(runner: runner) }
    }
}

private struct BriefStart: View {
    let isOn: Bool
    let setUp: () -> Void

    var body: some View {
        if isOn {
            ContentUnavailableView {
                Label("No brief yet", systemImage: "sun.horizon")
            } description: {
                Text("It will be made at the time you chose. You can also make one now.")
            }
        } else {
            ContentUnavailableView {
                Label("Start your day with a brief", systemImage: "sun.horizon")
            } description: {
                Text("Today's events, reminders that are due, and news from the sources you choose, once a day. It is off, and the app does not use the network until you turn it on.")
            } actions: {
                Button("Set Up…", action: setUp).buttonStyle(.borderedProminent)
            }
        }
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
    @State private var translation = LanguageAvailability.Status.installed
    @State private var download: TranslationSession.Configuration?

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
                Section {
                    Picker("News about", selection: Binding { runner.area } set: { runner.setArea($0) }) {
                        Text("Everywhere").tag(NewsArea.everywhere)
                        Text("The Nordic countries, Norway first").tag(NewsArea.nordic)
                    }
                } footer: {
                    if runner.area == .nordic {
                        Text("News from the neighbours and from the rest of the world gets a card of its own, after the Norwegian news. Simple rules choose the country of a story, by its source, its section and the places it names, and they can be wrong.")
                            .foregroundStyle(.secondary)
                    }
                }
                if !runner.contents.chosen.isDisjoint(with: BriefSource.inNorwegian.map(\.url)) {
                    Section {
                        Picker("Show Norwegian news in", selection: Binding { runner.language } set: { runner.setLanguage($0) }) {
                            Text("Norwegian").tag(NewsLanguage.original)
                            Text("English").tag(NewsLanguage.english)
                        }
                        if runner.language == .english && translation != .installed {
                            HStack {
                                Text("macOS needs to download Norwegian and English for translation first.").foregroundStyle(.secondary)
                                Spacer()
                                Button("Download…") { download = NewsTranslator.download }
                            }
                        }
                        if runner.language == .english {
                            Toggle(isOn: Binding { runner.translatesNRK } set: { runner.setTranslatesNRK($0) }) {
                                Text("Translate NRK too")
                                Text("NRK asks that its titles and texts are not changed. A translation on your Mac is your own choice.")
                            }
                        }
                    } footer: {
                        Text("Translated by macOS on this Mac. A translation can be wrong: click a story to see the original. Stories are put under a topic by simple rules, which can also be wrong.")
                            .foregroundStyle(.secondary)
                    }
                    .task(id: runner.language) { translation = await NewsTranslator.status() }
                    .translationTask(download) { session in
                        // macOS asks the user before it downloads anything.
                        nonisolated(unsafe) let session = session
                        try? await session.prepareTranslation()
                        translation = await NewsTranslator.status()
                        if translation == .installed { runner.setLanguage(runner.language) }
                    }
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
                Section("Norway and the North, in English") { ForEach(BriefSource.englishAboutTheNorth, content: row) }
                Section("Other Nordic countries, in English") { ForEach(BriefSource.nordic, content: row) }
                Section {
                    ForEach(BriefSource.warnings, content: row)
                    if !runner.contents.chosen.isDisjoint(with: BriefSource.warnings.map(\.url)) {
                        Picker("Warnings for", selection: Binding { runner.contents.county } set: { runner.setCounty($0) }) {
                            Text("All of Norway").tag(County?.none)
                            Divider()
                            ForEach(County.allCases) { Text(verbatim: $0.name).tag(County?.some($0)) }
                        }
                    }
                } header: {
                    Text("Norwegian official warnings")
                } footer: {
                    if !runner.contents.chosen.isDisjoint(with: BriefSource.warnings.map(\.url)) {
                        Text("Used from the next brief on. With a county, MET Norway is asked only for that county's warnings on land, so it learns which county you chose, and Varsom's are filtered on this Mac by the places they name.")
                            .foregroundStyle(.secondary)
                    }
                }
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

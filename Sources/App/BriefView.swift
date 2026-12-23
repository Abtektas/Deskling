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
            header("News")
            ForEach(Array(brief.news.enumerated()), id: \.offset) { _, line in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: line.title).bold()
                    if let text = line.text { Text(verbatim: text) }
                    Text(verbatim: line.source).font(.caption).foregroundStyle(.secondary)
                    if let link = line.link { Text(verbatim: link.absoluteString).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
        }
        .textSelection(.enabled)
    }

    private func header(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.headline).padding(.top, 4).accessibilityAddTraits(.isHeader)
    }
}

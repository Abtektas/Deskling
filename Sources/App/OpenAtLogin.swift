import AppKit
import ServiceManagement
import SwiftUI

/// The switch shows what macOS says, because the user can also change this in System Settings.
struct OpenAtLoginSwitch: View {
    @State private var status = SMAppService.mainApp.status
    @State private var failure: String?

    private var isOn: Binding<Bool> {
        Binding { status == .enabled || status == .requiresApproval } set: { turnOn in
            failure = nil
            do {
                if turnOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch { failure = error.localizedDescription }
            status = SMAppService.mainApp.status
            // An error is also reported when the only thing missing is the approval.
            if turnOn && status == .requiresApproval { failure = nil }
        }
    }

    var body: some View {
        Group {
            Toggle("Open this app at login", isOn: isOn)
            if status == .requiresApproval {
                HStack {
                    Label("macOS doesn't allow this yet. Turn the app on in System Settings > General > Login Items.",
                          systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Settings…") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            if let failure { Label { Text(verbatim: failure) } icon: { Image(systemName: "exclamationmark.triangle") } }
        }
        .onAppear { status = SMAppService.mainApp.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }
}

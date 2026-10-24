import SwiftUI

struct SettingsView: View {
    @Environment(Session.self) private var session
    @State private var settings: SettingsResponse?
    @State private var apiVersion: String?
    @State private var error: String?
    @State private var testSent = false
    @State private var busy = false
    @State private var confirmingLogOut = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { Task { await sendTest() } } label: {
                        Label { Text("Send Test Notification") } icon: { IconTile(systemName: "paperplane.fill", color: .blue) }
                    }
                    .disabled(busy)
                } header: {
                    Text("Notifications")
                } footer: {
                    Text(testSent
                        ? "Test sent to \(settings?.channels.pushDevices ?? 0) device(s) and email. It should arrive within a few seconds."
                        : "Alerts reach you by email, and as push notifications through the Beacon web app on your Home Screen. Native push in this app needs Apple's paid Developer Program.")
                }

                if let error { Section { ErrorRow(message: error) } }

                if let settings {
                    channels(settings)
                    demo(settings)
                }

                Section("About") {
                    LabeledContent("App Version", value: appVersion)
                    LabeledContent("API", value: apiVersion.map { "Healthy · \($0)" } ?? "Checking…")
                }

                Section {
                    Button("Log Out", role: .destructive) { confirmingLogOut = true }
                        .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Settings")
            .refreshable { await load() }
            .task { await load() }
            .confirmationDialog("Log out of Beacon?", isPresented: $confirmingLogOut, titleVisibility: .visible) {
                Button("Log Out", role: .destructive) { session.logOut() }
            } message: {
                Text("You'll need the password to see your products again.")
            }
            .sensoryFeedback(.success, trigger: testSent)
        }
    }

    private func channels(_ s: SettingsResponse) -> some View {
        Section("Alert Channels") {
            Toggle(isOn: binding(\.pushEnabled)) {
                ChannelLabel(title: "Push", detail: s.channels.vapid ? "\(s.channels.pushDevices) device\(s.channels.pushDevices == 1 ? "" : "s")" : "VAPID key not set", tile: IconTile(systemName: "bell.badge.fill", color: .red))
            }
            Toggle(isOn: binding(\.emailEnabled)) {
                ChannelLabel(title: "Email", detail: s.channels.email ? "Configured" : "Not set up", tile: IconTile(systemName: "envelope.fill", color: .blue))
            }
            Toggle(isOn: binding(\.pagerdutyEnabled)) {
                ChannelLabel(title: "PagerDuty", detail: s.channels.pagerduty ? "Configured" : "Not set up", tile: IconTile(systemName: "phone.fill", color: .green))
            }
            ChannelLabel(
                title: "Dead-Man's Switch",
                detail: s.channels.healthchecks ? "healthchecks.io gets a ping every minute" : "healthchecks.io not set up",
                tile: IconTile(systemName: "timer", color: .gray))
        }
    }

    private func demo(_ s: SettingsResponse) -> some View {
        let broken = s.demo == "broken"
        return Section {
            LabeledContent {
                Text(broken ? "Returning 503" : "Healthy")
            } label: {
                Label { Text("Demo Target") } icon: { StatusSymbol(status: broken ? .down : .up, size: 20) }
            }
            Button("Break Demo Target", role: .destructive) { Task { await demo("break") } }
                .disabled(busy || broken)
            Button("Fix Demo Target") { Task { await demo("fix") } }
                .disabled(busy || !broken)
        } header: {
            Text("Demo")
        } footer: {
            Text(broken
                ? "The demo target returns 503. Expect a DOWN alert within 1–2 minutes."
                : "Break the demo target to watch Beacon detect, alert and recover, live.")
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    /// A switch bound to one alert setting; flipping it PATCHes /settings.
    private func binding(_ key: WritableKeyPath<AlertSettings, Bool>) -> Binding<Bool> {
        Binding {
            settings?.settings[keyPath: key] ?? false
        } set: { value in
            settings?.settings[keyPath: key] = value
            Task { await save(key, value) }
        }
    }

    private func save(_ key: WritableKeyPath<AlertSettings, Bool>, _ value: Bool) async {
        let field: String = switch key {
        case \.pushEnabled: "pushEnabled"
        case \.emailEnabled: "emailEnabled"
        default: "pagerdutyEnabled"
        }
        do {
            let updated: AlertSettings = try await API.shared.send("PATCH", "/settings", body: [field: value])
            settings?.settings = updated
        } catch {
            self.error = error.localizedDescription
            await load()
        }
    }

    private func load() async {
        do {
            async let s: SettingsResponse = API.shared.get("/settings")
            async let h: Health = API.shared.get("/health")
            let (loaded, health) = try await (s, h)
            settings = loaded
            apiVersion = health.version
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func sendTest() async {
        busy = true
        defer { busy = false }
        do {
            struct Queued: Decodable {}
            let _: Queued = try await API.shared.send("POST", "/notifications/test")
            testSent = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func demo(_ action: String) async {
        busy = true
        defer { busy = false }
        do {
            struct Toggled: Decodable {}
            let _: Toggled = try await API.shared.send("POST", "/demo/\(action)")
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct ChannelLabel: View {
    var title: String
    var detail: String
    var tile: IconTile

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            tile
        }
    }
}

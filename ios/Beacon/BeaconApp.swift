import SwiftUI

/// Beacon for iPhone: native SwiftUI on Apple's own components, so the tab bar, toolbars,
/// sheets and controls are the system's Liquid Glass (ADR 0017).
@main
struct BeaconApp: App {
    @State private var session = Session()
    @State private var store = StatusStore()

    var body: some Scene {
        WindowGroup {
            Group {
                if session.isLoggedIn {
                    MainTabs()
                } else {
                    LoginView()
                }
            }
            .environment(session)
            .environment(store)
        }
    }
}

enum AppTab: Hashable {
    case status, incidents, settings
}

/// A product to open; `justAdded` checks it straight away instead of waiting for the probe.
struct ProductRoute: Hashable {
    var id: String
    var justAdded = false
}

struct MainTabs: View {
    @Environment(StatusStore.self) private var store
    @State private var tab = AppTab.status

    var body: some View {
        TabView(selection: $tab) {
            Tab("Status", systemImage: "waveform.path.ecg", value: AppTab.status) {
                StatusView()
            }
            Tab("Incidents", systemImage: "bell", value: AppTab.incidents) {
                IncidentsView()
            }
            .badge(store.openIncidents)
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .task { await store.keepFresh() }
    }
}

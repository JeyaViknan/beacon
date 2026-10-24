import SwiftUI

struct IncidentsView: View {
    private enum Filter: String, CaseIterable, Identifiable {
        case open = "Open", all = "All"
        var id: Self { self }
    }

    @State private var filter = Filter.open
    @State private var incidents: [Incident] = []
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Show", selection: $filter) {
                        ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                if let error { Section { ErrorRow(message: error) } }
                if !incidents.isEmpty {
                    Section {
                        ForEach(incidents) { incident in
                            NavigationLink(value: ProductRoute(id: incident.productId)) {
                                IncidentRow(incident: incident, showProduct: true)
                            }
                        }
                    }
                }
            }
            .listSectionSpacing(.compact)
            .overlay {
                if loaded && incidents.isEmpty && error == nil {
                    ContentUnavailableView {
                        Label(filter == .open ? "No Open Incidents" : "No Incidents", systemImage: "checkmark.seal")
                    } description: {
                        Text(filter == .open ? "Everything Beacon checks is up." : "When a product goes down, its incident shows up here.")
                    }
                    .padding(.top, 120)
                }
            }
            .navigationTitle("Incidents")
            .navigationDestination(for: ProductRoute.self) { ProductDetailView(id: $0.id) }
            .refreshable { await load() }
            .task(id: filter) { await load() }
        }
    }

    private func load() async {
        do {
            incidents = try await API.shared.get("/incidents?state=\(filter == .open ? "open" : "all")&limit=50")
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loaded = true
    }
}

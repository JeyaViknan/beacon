import SwiftUI

struct StatusView: View {
    @Environment(StatusStore.self) private var store
    @State private var filter: Kind? = nil
    @State private var adding = false
    @State private var path: [ProductRoute] = []

    private var products: [ProductSummary] {
        store.products.filter { filter == nil || $0.kind == filter }.sortedForStatus()
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    Overview(summary: store.summary, updatedAt: store.updatedAt)
                }

                Section {
                    Picker("Show", selection: $filter) {
                        Text("All").tag(Kind?.none)
                        ForEach(Kind.allCases) { Text($0.label).tag(Kind?.some($0)) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if let error = store.error {
                    Section { ErrorRow(message: error) }
                }

                if !products.isEmpty {
                    Section("Products") {
                        ForEach(products) { product in
                            NavigationLink(value: ProductRoute(id: product.id)) {
                                ProductRow(product: product)
                            }
                        }
                    }
                }
            }
            .listSectionSpacing(.compact)
            .overlay {
                if store.loaded && products.isEmpty && store.error == nil {
                    if filter == nil {
                        ContentUnavailableView {
                            Label("No Products Yet", systemImage: "antenna.radiowaves.left.and.right")
                        } description: {
                            Text("Paste a site's link and Beacon checks it every minute.")
                        } actions: {
                            Button("Add Product") { adding = true }
                                .buttonStyle(.glassProminent)
                        }
                        .padding(.top, 220)
                    } else {
                        ContentUnavailableView(
                            filter == .client ? "No Client Work" : "No Personal Products",
                            systemImage: "antenna.radiowaves.left.and.right"
                        )
                        .padding(.top, 220)
                    }
                }
            }
            .navigationTitle("Status")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add Product", systemImage: "plus") { adding = true }
                }
            }
            .refreshable { await store.refresh() }
            .navigationDestination(for: ProductRoute.self) { route in
                ProductDetailView(id: route.id, justAdded: route.justAdded)
            }
            .sheet(isPresented: $adding) {
                ProductFormView(editing: nil) { product in
                    Task { await store.refresh() }
                    path.append(ProductRoute(id: product.id, justAdded: true))
                }
            }
        }
    }
}

/// The overall state, how fresh it is, and the count per status.
private struct Overview: View {
    var summary: Summary?
    var updatedAt: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                StatusSymbol(status: summary?.status ?? .unknown, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary?.label ?? "Checking…")
                        .font(.title3.bold())
                    TimelineView(.periodic(from: .now, by: 5)) { context in
                        Text("Updated \(Format.ago(updatedAt, now: context.date)) · every minute")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
            if let summary {
                Divider()
                HStack {
                    Count(value: summary.up, status: .up)
                    Count(value: summary.degraded, status: .degraded)
                    Count(value: summary.down, status: .down)
                    Count(value: summary.paused, status: .paused)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private struct Count: View {
        var value: Int
        var status: Status

        var body: some View {
            VStack(spacing: 2) {
                Text("\(value)")
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(value > 0 ? AnyShapeStyle(status.color) : AnyShapeStyle(.tertiary))
                Text(status.label).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct ProductRow: View {
    var product: ProductSummary

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            StatusSymbol(status: product.status, size: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(product.name).font(.headline).lineLimit(1)
                    Spacer()
                    Text(Format.uptime(product.uptime30d))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    Text(subtitle(now: context.date))
                        .font(.subheadline)
                        .foregroundStyle(failing ? AnyShapeStyle(product.status.color) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                        .monospacedDigit()
                }
                Strip24h(ratios: product.strip24h)
                    .padding(.top, 6)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(product.name): \(product.status.label)")
    }

    private var failing: Bool { product.status == .down || product.status == .degraded }

    private func subtitle(now: Date) -> String {
        let first = failing ? (product.lastError ?? product.status.label) : "\(product.status.label) · \(Format.latency(product.lastLatencyMs))"
        return "\(first) · \(Format.ago(product.lastCheckAt, now: now))"
    }
}

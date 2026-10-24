import Charts
import SwiftUI

struct ProductDetailView: View {
    var id: String
    var justAdded = false

    @Environment(StatusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var detail: ProductDetail?
    @State private var latency: [SeriesPoint] = []
    @State private var daily: [SeriesPoint] = []
    @State private var checks: [CheckRow] = []
    @State private var incidents: [Incident] = []
    @State private var error: String?
    @State private var testResult: CheckResult?
    @State private var testing = false
    @State private var autoTested = false
    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var busy = false

    var body: some View {
        List {
            if let error { Section { ErrorRow(message: error) } }
            if let detail {
                header(detail)
                if testing || testResult != nil || justAdded { testSection(detail.product) }
                if let incident = detail.openIncident { incidentSection(incident) }
                uptimeSection(detail)
                Section("Response Time, 24 Hours") { LatencyChart(points: latency) }
                Section("Daily Uptime, 30 Days") { DailyBars(points: daily) }
                Section("Incidents") {
                    if incidents.isEmpty {
                        Text("No incidents").foregroundStyle(.secondary)
                    } else {
                        ForEach(incidents) { IncidentRow(incident: $0) }
                    }
                }
                Section("Recent Checks") {
                    if checks.isEmpty { Text("No checks yet").foregroundStyle(.secondary) }
                    ForEach(checks) { CheckRowView(check: $0) }
                }
                details(detail.product)
            } else if error == nil {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
        }
        .navigationTitle(detail?.product.name ?? "Product")
        .toolbar { toolbar }
        .refreshable { await load() }
        .task {
            await load()
            if justAdded && !autoTested {
                autoTested = true
                await runTest()
            }
        }
        .sheet(isPresented: $editing) {
            if let product = detail?.product {
                ProductFormView(editing: product) { _ in Task { await load() } }
            }
        }
        .confirmationDialog(
            "Delete \(detail?.product.name ?? "product")?", isPresented: $confirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete Product", role: .destructive) { Task { await delete() } }
        } message: {
            Text("Beacon stops checking it immediately. Its history expires on its own; incidents stay in the feed.")
        }
        .sensoryFeedback(.success, trigger: testResult?.checkedAt) { _, _ in testResult?.ok == true }
        .sensoryFeedback(.error, trigger: testResult?.checkedAt) { _, _ in testResult?.ok == false }
    }

    // MARK: - Sections

    private func header(_ d: ProductDetail) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                StatusLabel(status: d.product.status, font: .title2.bold())
                TimelineView(.periodic(from: .now, by: 10)) { context in
                    Text(headerLine(d.product, now: context.date))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if let lastError = d.product.lastError, d.product.status == .down || d.product.status == .degraded {
                    Text(lastError).font(.subheadline).foregroundStyle(.red)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func headerLine(_ p: Product, now: Date) -> String {
        let since = p.statusSince.map { "for \(Format.since($0, now: now)) · " } ?? ""
        return since + p.kind.label
    }

    private func testSection(_ p: Product) -> some View {
        Section {
            if testing {
                Label("Checking \(p.name)…", systemImage: "bolt.horizontal")
                    .foregroundStyle(.secondary)
            } else if let r = testResult {
                LabeledContent {
                    Text(Format.latency(r.latencyMs)).monospacedDigit()
                } label: {
                    Label {
                        Text(r.ok ? "OK · HTTP \(r.httpCode ?? 200)" : (r.error ?? "Failed"))
                    } icon: {
                        StatusSymbol(status: r.ok ? .up : .down, size: 20)
                    }
                }
            }
        } footer: {
            if justAdded {
                Text("Added. Beacon checks it every \(p.intervalMin == 1 ? "minute" : "\(p.intervalMin) minutes") from now on and alerts you if it goes down.")
            }
        }
    }

    private func incidentSection(_ incident: Incident) -> some View {
        Section("Open Incident") {
            IncidentRow(incident: incident)
            if incident.state == .open {
                Button("Acknowledge", systemImage: "hand.raised") { Task { await acknowledge(incident) } }
                    .disabled(busy)
            }
        }
    }

    private func uptimeSection(_ d: ProductDetail) -> some View {
        Section("Uptime") {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 14) {
                GridRow {
                    Stat(label: "24 hours", value: Format.uptime(d.stats.uptime24h))
                    Stat(label: "7 days", value: Format.uptime(d.stats.uptime7d))
                    Stat(label: "30 days", value: Format.uptime(d.stats.uptime30d))
                }
                GridRow {
                    Stat(label: "Average, 24 h", value: Format.latency(d.stats.avgLatency24h))
                    Stat(label: "p95, last hour", value: Format.latency(d.stats.p95Latency1h))
                    Stat(label: "SLO target", value: "\(d.stats.sloTarget.formatted())%")
                }
            }
            .padding(.vertical, 4)
            ErrorBudgetRow(budget: d.stats.errorBudget, sloTarget: d.stats.sloTarget)
        }
    }

    @ViewBuilder
    private func details(_ p: Product) -> some View {
        Section("Check") {
            VStack(alignment: .leading, spacing: 2) {
                Text("Link")
                Text("\(p.method) \(p.checkUrl)").font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled)
            }
            LabeledContent("Expect", value: "HTTP \(p.expectedStatus)\(p.keyword.map { " · “\($0)”" } ?? "")")
            LabeledContent("Every", value: p.intervalMin == 1 ? "1 minute" : "\(p.intervalMin) minutes")
            LabeledContent("Timeout", value: "\(p.timeoutMs / 1000) s")
            LabeledContent("Slow Over", value: Format.latency(Double(p.latencyWarnMs)))
            LabeledContent("Alerts", value: "Down after \(p.openAfter), up after \(p.resolveAfter)")
            if let cert = p.certExpiresAt {
                LabeledContent("TLS Certificate", value: "Expires \(Format.day(cert))")
            }
        }
        if !p.regions.isEmpty {
            Section("Regions") {
                ForEach(p.regions.keys.sorted(), id: \.self) { region in
                    if let r = p.regions[region] {
                        LabeledContent {
                            Text(Format.ago(r.at)).monospacedDigit()
                        } label: {
                            Label { Text(region) } icon: { StatusSymbol(status: r.ok ? .up : .down, size: 20) }
                        }
                    }
                }
            }
        }
        if !p.note.isEmpty || !p.stack.isEmpty {
            Section("About") {
                if !p.note.isEmpty { Text(p.note) }
                if !p.stack.isEmpty {
                    Text(p.stack.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        if let live = p.liveUrl.flatMap(URL.init(string:)) {
            Section {
                Link(destination: live) { Label("Open Live Site", systemImage: "globe") }
                if let gh = p.githubUrl.flatMap(URL.init(string:)) {
                    Link(destination: gh) { Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right") }
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let product = detail?.product {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Test Now", systemImage: "bolt") { Task { await runTest() } }
                    .disabled(testing)
                Menu("More", systemImage: "ellipsis") {
                    Button("Edit", systemImage: "pencil") { editing = true }
                    Button(product.enabled ? "Pause Checks" : "Resume Checks", systemImage: product.enabled ? "pause" : "play") {
                        Task { await setPaused(product.enabled) }
                    }
                    Divider()
                    Button("Delete Product", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                }
            }
        }
    }

    // MARK: - Data

    private func load() async {
        do {
            async let d: ProductDetail = API.shared.get("/products/\(id)")
            async let l: Series = API.shared.get("/products/\(id)/series?range=24h")
            async let m: Series = API.shared.get("/products/\(id)/series?range=30d")
            async let c: [CheckRow] = API.shared.get("/products/\(id)/checks?limit=20")
            async let i: [Incident] = API.shared.get("/products/\(id)/incidents?limit=20")
            (detail, latency, daily, checks, incidents) = try await (d, l.points, m.points, c, i)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func runTest() async {
        testing = true
        defer { testing = false }
        do {
            testResult = try await API.shared.send("POST", "/products/\(id)/test")
            checks = (try? await API.shared.get("/products/\(id)/checks?limit=20")) ?? checks
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func setPaused(_ pause: Bool) async {
        do {
            let _: Product = try await API.shared.send("POST", "/products/\(id)/\(pause ? "pause" : "resume")")
            await load()
            await store.refresh()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func acknowledge(_ incident: Incident) async {
        busy = true
        defer { busy = false }
        let ref = incident.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? incident.id
        do {
            let _: Incident = try await API.shared.send("POST", "/products/\(id)/incidents/\(ref)/ack")
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func delete() async {
        do {
            try await API.shared.perform("DELETE", "/products/\(id)")
            await store.refresh()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct Stat: View {
    var label: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }
    }
}

private struct ErrorBudgetRow: View {
    var budget: ErrorBudget
    var sloTarget: Double

    var body: some View {
        if budget.monitoredMin <= 0 {
            Text("The error budget appears after the first checks.").font(.footnote).foregroundStyle(.secondary)
        } else {
            let ratio = budget.remainingRatio ?? 0
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent("Error Budget, 30 Days") {
                    Text(ratio > 0
                        ? String(format: "%.1f of %.1f min left", budget.remainingMin, budget.budgetMin)
                        : String(format: "Over by %.1f min", abs(budget.remainingMin)))
                        .monospacedDigit()
                }
                ProgressView(value: max(0, min(1, ratio)))
                    .tint(ratio <= 0 ? .red : ratio < 0.25 ? .orange : .green)
            }
        }
    }
}

private struct CheckRowView: View {
    var check: CheckRow

    var body: some View {
        LabeledContent {
            Text(Format.latency(check.latencyMs)).monospacedDigit()
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 1) {
                    Text(check.ok ? "HTTP \(check.httpCode ?? 200)" : (check.error ?? "Failed")).lineLimit(1)
                    Text("\(Format.time(check.at)) · \(check.region)\(check.manual ? " · manual" : "")")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            } icon: {
                StatusSymbol(status: check.ok ? .up : .down, size: 20)
            }
        }
    }
}

/// Average response time over 24 h in 5-minute buckets; buckets with a failed check are marked red.
private struct LatencyChart: View {
    var points: [SeriesPoint]

    var body: some View {
        let measured = points.filter { $0.latAvg != nil }
        Chart {
            ForEach(points.filter { ($0.uptime ?? 1) < 1 }) { p in
                RuleMark(x: .value("Time", p.t))
                    .foregroundStyle(.red.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 3))
            }
            ForEach(measured) { p in
                AreaMark(x: .value("Time", p.t), y: .value("Latency", p.latAvg ?? 0))
                    .foregroundStyle(.linearGradient(colors: [.accentColor.opacity(0.3), .accentColor.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Time", p.t), y: .value("Latency", p.latAvg ?? 0))
                    .foregroundStyle(Color.accentColor)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .interpolationMethod(.monotone)
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let date = value.as(Date.self) { Text(Format.clock(date)) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let ms = value.as(Double.self) { Text(ms >= 1000 ? "\((ms / 1000).formatted())s" : "\(Int(ms))") }
                }
            }
        }
        .environment(\.timeZone, ist)  // hour gridlines fall on IST hours
        .frame(height: 190)
        .padding(.vertical, 8)
        .overlay {
            if measured.isEmpty { Text("No data yet").font(.subheadline).foregroundStyle(.secondary) }
        }
        .accessibilityLabel("Response time over 24 hours")
    }
}

/// One capsule per IST day for 30 days, coloured by that day's uptime.
private struct DailyBars: View {
    var points: [SeriesPoint]

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 3) {
                ForEach(points) { p in
                    Capsule()
                        .fill(Strip24h.color(p.uptime))
                        .accessibilityLabel("\(Format.day(p.t)): \(p.uptime.map { String(format: "%.2f%% up", $0 * 100) } ?? "no data")")
                }
            }
            .frame(height: 40)
            if let first = points.first {
                HStack {
                    Text(Format.day(first.t))
                    Spacer()
                    Text("Today")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}

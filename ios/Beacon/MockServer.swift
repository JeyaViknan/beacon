import Foundation

/// Sample data for `-mock` launches: previews, screenshots and an offline demo. Mirrors the
/// web app's mock API; nothing here talks to the network.
@MainActor
final class MockServer {
    private var products: [ProductSummary]
    private var demoBroken = false

    init() {
        let now = Date.now
        func strip(_ bad: [Int: Double] = [:], missing: Int = 0) -> [Double?] {
            (0..<24).map { i in i < missing ? nil : (bad[i] ?? 1) }
        }
        products = [
            ProductSummary(
                id: "01JCLINIC", name: "Clinic Booking", kind: .client, note: "Appointment booking for a clinic chain",
                status: .down, statusSince: now.addingTimeInterval(-372), enabled: true, lastCheckAt: now.addingTimeInterval(-39),
                lastLatencyMs: 812, lastHttpCode: 502, lastError: "HTTP 502", sortOrder: 100, liveUrl: "https://clinic.example",
                openIncident: true, uptime30d: 99.41, strip24h: strip([22: 0.97, 23: 0.4])),
            ProductSummary(
                id: "01JMERIDIAN", name: "Meridian", kind: .client, note: "Logistics dashboard for a regional distributor",
                status: .degraded, statusSince: now.addingTimeInterval(-8040), enabled: true, lastCheckAt: now.addingTimeInterval(-39),
                lastLatencyMs: 3400, lastHttpCode: 200, lastError: "Slow: 3.4 s", sortOrder: 100, liveUrl: nil,
                openIncident: false, uptime30d: 99.87, strip24h: strip([10: 0.98])),
            ProductSummary(
                id: "01JNANKIV", name: "Nankiv", kind: .personal, note: "Portfolio site",
                status: .up, statusSince: now.addingTimeInterval(-90_000), enabled: true, lastCheckAt: now.addingTimeInterval(-39),
                lastLatencyMs: 312, lastHttpCode: 200, lastError: nil, sortOrder: 100, liveUrl: "https://nankiv.example",
                openIncident: false, uptime30d: 99.98, strip24h: strip()),
            ProductSummary(
                id: "01JDEMO", name: "Beacon Demo Target", kind: .personal, note: "Used for live demos",
                status: .up, statusSince: now.addingTimeInterval(-50_000), enabled: true, lastCheckAt: now.addingTimeInterval(-39),
                lastLatencyMs: 95, lastHttpCode: 200, lastError: nil, sortOrder: 999, liveUrl: nil,
                openIncident: false, uptime30d: 100, strip24h: strip(missing: 1)),
        ]
    }

    func respond(_ method: String, _ path: String, _ body: Data?) async throws -> (Int, Data) {
        try await Task.sleep(for: .milliseconds(250))
        let route = path.split(separator: "?").first.map(String.init) ?? path
        let parts = route.split(separator: "/").map(String.init)
        // Route on a key like "GET /products/:id/checks"; product and incident ids become ":id".
        let id = parts.count > 1 && parts[0] == "products" ? parts[1] : ""
        let key = method + " /" + parts.enumerated().map { i, part in
            (parts[0] == "products" && (i == 1 || i == 3)) ? ":id" : part
        }.joined(separator: "/")

        switch key {
        case "POST /auth/login":
            return try ok(LoginResponse(token: "mock", expiresAt: .now.addingTimeInterval(86_400)))
        case "GET /summary":
            return try ok(summary())
        case "GET /products":
            return try ok(products)
        case "POST /products":
            let input = try API.decoder.decode(ProductInput.self, from: body ?? Data())
            let new = ProductSummary(
                id: "01JNEW\(products.count)", name: input.name, kind: input.kind, note: input.note, status: .unknown,
                statusSince: .now, enabled: true, lastCheckAt: nil, lastLatencyMs: nil, lastHttpCode: nil, lastError: nil,
                sortOrder: input.sortOrder, liveUrl: input.liveUrl, openIncident: false, uptime30d: nil,
                strip24h: Array(repeating: nil, count: 24))
            products.append(new)
            return try ok(product(new, input: input), status: 201)
        case "GET /products/:id", "PATCH /products/:id", "DELETE /products/:id":
            guard let i = products.firstIndex(where: { $0.id == id }) else { return notFound() }
            if method == "DELETE" {
                products.remove(at: i)
                return (204, Data())
            }
            if method == "PATCH" {
                let input = try API.decoder.decode(ProductInput.self, from: body ?? Data())
                products[i].name = input.name
                products[i].kind = input.kind
                products[i].note = input.note
                return try ok(product(products[i], input: input))
            }
            return try ok(detail(products[i]))
        case "POST /products/:id/pause", "POST /products/:id/resume":
            guard let i = products.firstIndex(where: { $0.id == id }) else { return notFound() }
            let pause = parts[2] == "pause"
            products[i].enabled = !pause
            products[i].status = pause ? .paused : .unknown
            return try ok(product(products[i]))
        case "POST /products/:id/test":
            let down = products.first { $0.id == id }?.status == .down
            return try ok(CheckResult(
                productId: id, ok: !down, httpCode: down ? 502 : 200, latencyMs: down ? 640 : 184,
                error: down ? "HTTP 502" : nil, checkedAt: .now, region: "ap-south-1"))
        case "GET /products/:id/series":
            return try ok(series(range: path.contains("range=30d") ? "30d" : "24h"))
        case "GET /products/:id/checks":
            return try ok(checks(id))
        case "GET /products/:id/incidents":
            return try ok(incidents().filter { $0.productId == id })
        case "POST /products/:id/incidents/:id/ack":
            var incident = incidents()[0]
            incident.state = .acknowledged
            return try ok(incident)
        case "GET /incidents":
            let all = incidents()
            return try ok(path.contains("state=open") ? all.filter { $0.state != .resolved } : all)
        case "GET /settings":
            return try ok(settings())
        case "PATCH /settings":
            return try ok(settings().settings)
        case "POST /notifications/test":
            return try ok(["queued": true])
        case "POST /demo/break", "POST /demo/fix":
            demoBroken = parts[1] == "break"
            return try ok(["healthy": !demoBroken])
        case "GET /health":
            return try ok(Health(status: "ok", version: "mock"))
        default:
            return notFound()
        }
    }

    // MARK: - Fixtures

    private func summary() -> Summary {
        let count = { (s: Status) in self.products.filter { $0.status == s }.count }
        let down = count(.down), degraded = count(.degraded)
        return Summary(
            up: count(.up), degraded: degraded, down: down, paused: count(.paused), unknown: count(.unknown),
            total: products.count, state: down > 0 ? "down" : degraded > 0 ? "degraded" : "operational",
            label: down > 0 ? "\(down) product\(down == 1 ? "" : "s") down" : degraded > 0 ? "\(degraded) degraded" : "All systems operational")
    }

    private func product(_ s: ProductSummary, input: ProductInput? = nil) -> Product {
        let i = input ?? ProductInput(
            name: s.name, kind: s.kind, note: s.note, checkUrl: "https://\(s.name.lowercased().replacingOccurrences(of: " ", with: "-")).example/health",
            method: "GET", expectedStatus: "200-399", keyword: nil, timeoutMs: 10_000, intervalMin: 1, latencyWarnMs: 2_000,
            openAfter: 2, resolveAfter: 2, sloTarget: 99.5, liveUrl: s.liveUrl, githubUrl: nil, stack: ["React", "AWS"], sortOrder: s.sortOrder)
        return Product(
            id: s.id, name: i.name, kind: i.kind, note: i.note, checkUrl: i.checkUrl, method: i.method,
            expectedStatus: i.expectedStatus, keyword: i.keyword, timeoutMs: i.timeoutMs, intervalMin: i.intervalMin,
            latencyWarnMs: i.latencyWarnMs, openAfter: i.openAfter, resolveAfter: i.resolveAfter, sloTarget: i.sloTarget,
            liveUrl: i.liveUrl, githubUrl: i.githubUrl, stack: i.stack, sortOrder: i.sortOrder, enabled: s.enabled,
            status: s.status, statusSince: s.statusSince, lastCheckAt: s.lastCheckAt, lastLatencyMs: s.lastLatencyMs,
            lastHttpCode: s.lastHttpCode, lastError: s.lastError,
            regions: s.lastCheckAt == nil ? [:] : ["ap-south-1": RegionState(ok: s.status != .down, at: s.lastCheckAt!, latencyMs: s.lastLatencyMs, httpCode: s.lastHttpCode, error: s.lastError)],
            openIncidentSk: s.openIncident ? "INC#1" : nil, certExpiresAt: .now.addingTimeInterval(80 * 86_400))
    }

    private func detail(_ s: ProductSummary) -> ProductDetail {
        let fresh = s.uptime30d == nil
        return ProductDetail(
            product: product(s),
            stats: ProductStats(
                uptime24h: fresh ? nil : (s.status == .down ? 99.65 : 100), uptime7d: fresh ? nil : 99.94, uptime30d: s.uptime30d,
                avgLatency24h: s.lastLatencyMs, p95Latency1h: s.lastLatencyMs.map { $0 * 1.4 }, sloTarget: 99.5,
                errorBudget: ErrorBudget(budgetMin: 216, consumedMin: fresh ? 0 : 9, remainingMin: 207, remainingRatio: fresh ? nil : 0.958, monitoredMin: fresh ? 0 : 43_200)),
            openIncident: s.openIncident ? incidents()[0] : nil)
    }

    private func series(range: String) -> Series {
        let now = Date.now
        if range == "30d" {
            let days: [SeriesPoint] = (0..<30).map { (i: Int) -> SeriesPoint in
                let uptime: Double = i == 12 ? 0.97 : (i == 29 ? 0.996 : 1)
                return SeriesPoint(t: now.addingTimeInterval(Double(i - 29) * 86_400), uptime: uptime, latAvg: 300, latMax: 600)
            }
            return Series(range: range, points: days)
        }
        let buckets: [SeriesPoint] = (0..<288).map { (i: Int) -> SeriesPoint in
            let wave: Double = 300 + 80 * sin(Double(i) / 9) + Double((i * 37) % 60)
            let spike: Double = i % 41 == 0 ? wave * 2.2 : wave
            return SeriesPoint(t: now.addingTimeInterval(Double(i - 287) * 300), uptime: i > 280 ? 0.5 : 1, latAvg: spike, latMax: wave * 1.5)
        }
        return Series(range: range, points: buckets)
    }

    private func checks(_ id: String) -> [CheckRow] {
        let down = products.first { $0.id == id }?.status == .down
        return (0..<20).map { i in
            let failing = down && i < 3
            return CheckRow(
                at: .now.addingTimeInterval(Double(-60 * i - 39)), region: "ap-south-1", ok: !failing,
                httpCode: failing ? 502 : 200, latencyMs: Double(280 + (i * 53) % 140), error: failing ? "HTTP 502" : nil, manual: i == 5)
        }
    }

    private func incidents() -> [Incident] {
        [
            Incident(
                productId: "01JCLINIC", productName: "Clinic Booking", sk: "INC#1", id: "inc-1", state: .open,
                startedAt: .now.addingTimeInterval(-372), acknowledgedAt: nil, resolvedAt: nil, durationSec: nil, cause: "HTTP 502"),
            Incident(
                productId: "01JMERIDIAN", productName: "Meridian", sk: "INC#2", id: "inc-2", state: .resolved,
                startedAt: .now.addingTimeInterval(-3 * 86_400), acknowledgedAt: nil, resolvedAt: .now.addingTimeInterval(-3 * 86_400 + 480),
                durationSec: 480, cause: "Timeout after 10 s"),
        ]
    }

    private func settings() -> SettingsResponse {
        SettingsResponse(
            settings: AlertSettings(quorum: nil, pushEnabled: true, emailEnabled: true, pagerdutyEnabled: false),
            channels: Channels(pushDevices: 1, email: true, pagerduty: false, vapid: true, healthchecks: true),
            demo: demoBroken ? "broken" : "healthy", version: "mock", region: "ap-south-1")
    }

    private func ok<T: Encodable>(_ value: T, status: Int = 200) throws -> (Int, Data) {
        (status, try API.encoder.encode(value))
    }

    private func notFound() -> (Int, Data) {
        (404, Data(#"{"error":{"code":"not_found","message":"no such route"}}"#.utf8))
    }
}

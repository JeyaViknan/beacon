import SwiftUI

// Wire types for the Beacon API (HANDOVER §9), the same shapes the web app uses.
// JSON keys are camelCase, so Swift property names match them directly.

enum Status: String, Codable, CaseIterable, Sendable {
    case up = "UP", degraded = "DEGRADED", down = "DOWN", paused = "PAUSED", unknown = "UNKNOWN"

    var label: String {
        switch self {
        case .up: "Up"
        case .degraded: "Degraded"
        case .down: "Down"
        case .paused: "Paused"
        case .unknown: "Waiting"
        }
    }

    /// One symbol per status, so status never relies on colour alone.
    var symbol: String {
        switch self {
        case .up: "checkmark.circle.fill"
        case .degraded: "exclamationmark.triangle.fill"
        case .down: "xmark.circle.fill"
        case .paused: "pause.circle.fill"
        case .unknown: "clock.circle.fill"  // two layers, so the palette (white on gray) shows the hands
        }
    }

    var color: Color {
        switch self {
        case .up: .green
        case .degraded: .orange
        case .down: .red
        case .paused, .unknown: .gray
        }
    }

    /// Down first, then Degraded, Up, Waiting, Paused.
    var order: Int {
        switch self {
        case .down: 0
        case .degraded: 1
        case .up: 2
        case .unknown: 3
        case .paused: 4
        }
    }
}

enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
    case personal, client
    var id: Self { self }
    var label: String { self == .client ? "Client Work" : "Personal" }
}

struct ProductSummary: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var kind: Kind
    var note: String
    var status: Status
    var statusSince: Date?
    var enabled: Bool
    var lastCheckAt: Date?
    var lastLatencyMs: Double?
    var lastHttpCode: Int?
    var lastError: String?
    var sortOrder: Int
    var liveUrl: String?
    var openIncident: Bool
    var uptime30d: Double?
    var strip24h: [Double?]
}

extension [ProductSummary] {
    /// Down -> Degraded -> Up -> Waiting -> Paused, then sort order, then name.
    func sortedForStatus() -> [ProductSummary] {
        sorted {
            ($0.status.order, $0.sortOrder, $0.name.lowercased()) < ($1.status.order, $1.sortOrder, $1.name.lowercased())
        }
    }
}

struct Summary: Codable, Sendable {
    var up: Int
    var degraded: Int
    var down: Int
    var paused: Int
    var unknown: Int
    var total: Int
    var state: String  // "operational" | "degraded" | "down"
    var label: String

    var status: Status {
        switch state {
        case "down": .down
        case "degraded": .degraded
        default: .up
        }
    }
}

/// What the user edits. Optional fields encode as explicit nulls, so a PATCH can clear them.
struct ProductInput: Codable, Equatable, Sendable {
    var name: String
    var kind: Kind
    var note: String
    var checkUrl: String
    var method: String
    var expectedStatus: String
    var keyword: String?
    var timeoutMs: Int
    var intervalMin: Int
    var latencyWarnMs: Int
    var openAfter: Int
    var resolveAfter: Int
    var sloTarget: Double
    var liveUrl: String?
    var githubUrl: String?
    var stack: [String]
    var sortOrder: Int

    enum CodingKeys: String, CodingKey {
        case name, kind, note, checkUrl, method, expectedStatus, keyword, timeoutMs, intervalMin
        case latencyWarnMs, openAfter, resolveAfter, sloTarget, liveUrl, githubUrl, stack, sortOrder
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(kind, forKey: .kind)
        try c.encode(note, forKey: .note)
        try c.encode(checkUrl, forKey: .checkUrl)
        try c.encode(method, forKey: .method)
        try c.encode(expectedStatus, forKey: .expectedStatus)
        try c.encode(keyword, forKey: .keyword)
        try c.encode(timeoutMs, forKey: .timeoutMs)
        try c.encode(intervalMin, forKey: .intervalMin)
        try c.encode(latencyWarnMs, forKey: .latencyWarnMs)
        try c.encode(openAfter, forKey: .openAfter)
        try c.encode(resolveAfter, forKey: .resolveAfter)
        try c.encode(sloTarget, forKey: .sloTarget)
        try c.encode(liveUrl, forKey: .liveUrl)
        try c.encode(githubUrl, forKey: .githubUrl)
        try c.encode(stack, forKey: .stack)
        try c.encode(sortOrder, forKey: .sortOrder)
    }
}

struct RegionState: Codable, Hashable, Sendable {
    var ok: Bool
    var at: Date
    var latencyMs: Double?
    var httpCode: Int?
    var error: String?
}

struct Product: Codable, Identifiable, Sendable {
    var id: String
    var name: String
    var kind: Kind
    var note: String
    var checkUrl: String
    var method: String
    var expectedStatus: String
    var keyword: String?
    var timeoutMs: Int
    var intervalMin: Int
    var latencyWarnMs: Int
    var openAfter: Int
    var resolveAfter: Int
    var sloTarget: Double
    var liveUrl: String?
    var githubUrl: String?
    var stack: [String]
    var sortOrder: Int
    var enabled: Bool
    var status: Status
    var statusSince: Date?
    var lastCheckAt: Date?
    var lastLatencyMs: Double?
    var lastHttpCode: Int?
    var lastError: String?
    var regions: [String: RegionState]
    var openIncidentSk: String?
    var certExpiresAt: Date?

    var input: ProductInput {
        ProductInput(
            name: name, kind: kind, note: note, checkUrl: checkUrl, method: method, expectedStatus: expectedStatus,
            keyword: keyword, timeoutMs: timeoutMs, intervalMin: intervalMin, latencyWarnMs: latencyWarnMs,
            openAfter: openAfter, resolveAfter: resolveAfter, sloTarget: sloTarget, liveUrl: liveUrl,
            githubUrl: githubUrl, stack: stack, sortOrder: sortOrder)
    }
}

enum IncidentState: String, Codable, Sendable {
    case open = "OPEN", acknowledged = "ACKNOWLEDGED", resolved = "RESOLVED"

    var label: String {
        switch self {
        case .open: "Open"
        case .acknowledged: "Acknowledged"
        case .resolved: "Resolved"
        }
    }

    var symbol: String {
        switch self {
        case .open: "xmark.circle.fill"
        case .acknowledged: "exclamationmark.triangle.fill"
        case .resolved: "checkmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .open: .red
        case .acknowledged: .orange
        case .resolved: .green
        }
    }
}

struct Incident: Codable, Identifiable, Hashable, Sendable {
    var productId: String
    var productName: String
    var sk: String
    var id: String
    var state: IncidentState
    var startedAt: Date
    var acknowledgedAt: Date?
    var resolvedAt: Date?
    var durationSec: Double?
    var cause: String
}

struct ErrorBudget: Codable, Sendable {
    var budgetMin: Double
    var consumedMin: Double
    var remainingMin: Double
    var remainingRatio: Double?
    var monitoredMin: Double
}

struct ProductStats: Codable, Sendable {
    var uptime24h: Double?
    var uptime7d: Double?
    var uptime30d: Double?
    var avgLatency24h: Double?
    var p95Latency1h: Double?
    var sloTarget: Double
    var errorBudget: ErrorBudget
}

struct ProductDetail: Codable, Sendable {
    var product: Product
    var stats: ProductStats
    var openIncident: Incident?
}

struct SeriesPoint: Codable, Identifiable, Sendable {
    var t: Date
    var uptime: Double?
    var latAvg: Double?
    var latMax: Double?
    var id: Date { t }
}

struct Series: Codable, Sendable {
    var range: String
    var points: [SeriesPoint]
}

struct CheckRow: Codable, Identifiable, Sendable {
    var at: Date
    var region: String
    var ok: Bool
    var httpCode: Int?
    var latencyMs: Double?
    var error: String?
    var manual: Bool
    var id: String { "\(at.timeIntervalSince1970)-\(region)-\(manual)" }
}

struct CheckResult: Codable, Sendable {
    var productId: String
    var ok: Bool
    var httpCode: Int?
    var latencyMs: Double?
    var error: String?
    var checkedAt: Date
    var region: String
}

struct AlertSettings: Codable, Sendable {
    var quorum: Int?
    var pushEnabled: Bool
    var emailEnabled: Bool
    var pagerdutyEnabled: Bool
}

struct Channels: Codable, Sendable {
    var pushDevices: Int
    var email: Bool
    var pagerduty: Bool
    var vapid: Bool
    var healthchecks: Bool
}

struct SettingsResponse: Codable, Sendable {
    var settings: AlertSettings
    var channels: Channels
    var demo: String  // "healthy" | "broken"
    var version: String
    var region: String?
}

struct Health: Codable, Sendable {
    var status: String
    var version: String
}

struct LoginResponse: Codable, Sendable {
    var token: String
    var expiresAt: Date
}

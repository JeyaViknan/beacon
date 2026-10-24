import Foundation

// Times are stored in UTC and shown in IST (HANDOVER §3).

let ist = TimeZone(identifier: "Asia/Kolkata")!

private func formatter(_ format: String) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_GB")
    f.timeZone = ist
    f.dateFormat = format
    return f
}

private let dateTimeIST = formatter("d MMM, HH:mm 'IST'")
private let timeIST = formatter("HH:mm:ss")
private let clockIST = formatter("HH:mm")
private let dayIST = formatter("d MMM")

enum Format {
    static func dateTime(_ date: Date) -> String { dateTimeIST.string(from: date) }
    static func time(_ date: Date) -> String { timeIST.string(from: date) }
    static func clock(_ date: Date) -> String { clockIST.string(from: date) }
    static func day(_ date: Date) -> String { dayIST.string(from: date) }

    static func latency(_ ms: Double?) -> String {
        guard let ms else { return "—" }
        return ms >= 1000 ? String(format: "%.1f s", ms / 1000) : "\(Int(ms.rounded())) ms"
    }

    static func uptime(_ percent: Double?) -> String {
        guard let percent else { return "—" }
        return String(format: "%.2f%%", percent)
    }

    /// "2h 14m", "45s", "3d 4h": how long something has been going on.
    static func duration(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        let d = s / 86_400, h = (s % 86_400) / 3600, m = (s % 3600) / 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m \(s % 60)s" }
        return "\(s)s"
    }

    static func since(_ date: Date, now: Date = .now) -> String { duration(now.timeIntervalSince(date)) }

    /// "12s ago", "3m ago".
    static func ago(_ date: Date?, now: Date = .now) -> String {
        guard let date else { return "never" }
        return "\(duration(now.timeIntervalSince(date)).split(separator: " ").first ?? "0s") ago"
    }
}

import SwiftUI

/// A status's SF Symbol: white glyph on the status colour, like the system's own status icons.
struct StatusSymbol: View {
    var status: Status
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: status.symbol)
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, status.color)
            .font(.system(size: size))
            // The triangle is wider than the circles; a fixed frame keeps names aligned.
            .frame(width: size * 1.2)
            .accessibilityHidden(true)
    }
}

/// Status as symbol + text (never colour alone).
struct StatusLabel: View {
    var status: Status
    var font: Font = .subheadline.weight(.semibold)

    var body: some View {
        Label {
            Text(status.label).foregroundStyle(status.color)
        } icon: {
            StatusSymbol(status: status, size: 17)
        }
        .font(font)
    }
}

/// 24 capsules, one per hour (oldest left), coloured by that hour's uptime.
struct Strip24h: View {
    var ratios: [Double?]

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(ratios.indices, id: \.self) { i in
                Capsule()
                    .fill(Self.color(ratios[i]))
                    .frame(height: ratios[i] == nil ? 5 : 14)
            }
        }
        .frame(height: 14)
        .accessibilityElement()
        .accessibilityLabel(label)
    }

    static func color(_ ratio: Double?) -> Color {
        guard let ratio else { return Color(.tertiarySystemFill) }
        if ratio >= 0.999 { return .green }
        if ratio >= 0.95 { return .orange }
        return .red
    }

    private var label: String {
        let measured = ratios.compactMap { $0 }
        guard !measured.isEmpty else { return "Last 24 hours: no data yet" }
        let bad = measured.filter { $0 < 0.999 }.count
        return bad == 0 ? "Last 24 hours: no failed checks" : "Last 24 hours: \(bad) of \(measured.count) hours with failures"
    }
}

/// The coloured rounded square in front of a row, as in the Settings app.
struct IconTile: View {
    var systemName: String
    var color: Color

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(color.gradient, in: .rect(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct IncidentRow: View {
    var incident: Incident
    var showProduct = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: incident.state.symbol)
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, incident.state.color)
                .font(.title3)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(showProduct ? (incident.productName.isEmpty ? "Deleted product" : incident.productName) : incident.cause)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Text(incident.state.label)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(incident.state.color)
                }
                if showProduct {
                    Text(incident.cause).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                Text("\(Format.dateTime(incident.startedAt)) · \(duration)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 2)
    }

    private var duration: String {
        if let d = incident.durationSec { return Format.duration(d) }
        return "\(Format.since(incident.startedAt)) so far"
    }
}

/// An inline error, in the list's own style.
struct ErrorRow: View {
    var message: String

    var body: some View {
        Label {
            Text(message)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
        }
        .font(.subheadline)
    }
}

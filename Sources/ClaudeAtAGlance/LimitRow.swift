import SwiftUI
import GlanceCore

func color(for severity: Severity) -> Color {
    switch severity {
    case .normal: return .accentColor
    case .warning: return .orange
    case .critical: return .red
    }
}

/// One usage limit: label, bar, "N% used", reset line.
struct LimitRow: View {
    let limit: UsageLimit
    let dimmed: Bool
    let resetText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(limit.label).font(.system(size: 13, weight: .bold))
            // Drawn by hand: the system progress bar can ignore .tint (e.g. when the
            // panel isn't the key window), which lost the orange/red warning colours.
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.2))
                    Capsule()
                        .fill(color(for: limit.severity))
                        .frame(width: geo.size.width * min(max(limit.percent, 0), 100) / 100)
                }
            }
            .frame(height: 6)
            HStack {
                if let resetText {
                    Text(resetText).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(Int(limit.percent.rounded()))% used").font(.caption)
            }
        }
        .opacity(dimmed ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ResetFormatter.spokenSummary(label: limit.label, percent: limit.percent, resetText: resetText))
    }
}

/// Usage credits: label, bar (when capped), "$X of $Y used", what is left this month.
struct CreditRow: View {
    let credits: CreditUsage
    let dimmed: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Usage credits").font(.system(size: 13, weight: .bold))
            if credits.enabled && credits.limit != nil {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.2))
                        Capsule()
                            .fill(color(for: credits.severity))
                            .frame(width: geo.size.width * min(max(credits.percent, 0), 100) / 100)
                    }
                }
                .frame(height: 6)
            }
            HStack {
                if let detail = credits.detailText() {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(credits.usedText()).font(.caption)
            }
        }
        .opacity(dimmed ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(["Usage credits", credits.usedText(), credits.detailText()]
            .compactMap { $0 }.joined(separator: ", "))
    }
}

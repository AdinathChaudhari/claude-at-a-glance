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
/// When credits are off, the last capped figures seen are shown greyed with the reason and date.
struct CreditRow: View {
    let credits: CreditUsage
    let remembered: CreditSnapshot?
    let dimmed: Bool

    /// The saved figures, only while credits are off.
    private var shown: CreditSnapshot? { credits.enabled ? nil : remembered }

    private var leftText: String? {
        if let shown { return shown.offText(status: credits.usedText()) }
        return credits.detailText()
    }

    private var rightText: String { shown?.usedText() ?? credits.usedText() }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Usage credits").font(.system(size: 13, weight: .bold))
            if let shown {
                bar(percent: shown.percent, fill: Color.secondary.opacity(0.5))
            } else if credits.enabled && credits.limit != nil {
                bar(percent: credits.percent, fill: color(for: credits.severity))
            }
            HStack {
                if let leftText {
                    Text(leftText).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(rightText).font(.caption)
                    .foregroundStyle(shown == nil ? .primary : .secondary)
            }
        }
        .opacity(dimmed ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(["Usage credits", rightText, leftText].compactMap { $0 }.joined(separator: ", "))
    }

    private func bar(percent: Double, fill: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.2))
                Capsule()
                    .fill(fill)
                    .frame(width: geo.size.width * min(max(percent, 0), 100) / 100)
            }
        }
        .frame(height: 6)
    }
}

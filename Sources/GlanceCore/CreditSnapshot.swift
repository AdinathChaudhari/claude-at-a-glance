import Foundation

/// The last usage-credit figures seen while credits were on and capped. Kept on disk so the row
/// can still show "$X of $Y used" (greyed) after the server stops sending a cap, which it does
/// once credits are off, for example when they run out.
public struct CreditSnapshot: Codable, Sendable, Equatable {
    public let used: Double
    public let limit: Double
    public let currency: String
    public let seenAt: Date
    /// Fingerprint of the account the figures belong to (see `AccountFingerprint`); nil if unknown.
    public let account: String?

    public static let defaultsKey = "lastCredits"

    public init(used: Double, limit: Double, currency: String, seenAt: Date, account: String? = nil) {
        self.used = used
        self.limit = limit
        self.currency = currency
        self.seenAt = seenAt
        self.account = account
    }

    /// Nil unless credits are on and have a positive cap: only those figures are worth keeping.
    public init?(_ credits: CreditUsage, seenAt: Date, account: String? = nil) {
        guard credits.enabled, let limit = credits.limit, limit > 0 else { return nil }
        self.init(used: credits.used, limit: limit, currency: credits.currency, seenAt: seenAt, account: account)
    }

    /// 0–100, for the bar.
    public var percent: Double { min(max(used / limit * 100, 0), 100) }

    /// "$120.49 of $150.00 used".
    public func usedText(locale: Locale = .current) -> String {
        "\(money(used, locale: locale)) of \(money(limit, locale: locale)) used"
    }

    /// "Out of credits · as of Nov 30": why credits are off now, and when the figures were seen.
    public func offText(status: String, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.locale = locale
        style.timeZone = timeZone
        return "\(status) \u{00B7} as of \(seenAt.formatted(style))"
    }

    private func money(_ amount: Double, locale: Locale) -> String {
        amount.formatted(.currency(code: currency).locale(locale))
    }

    /// Stored snapshot; missing or unreadable data gives nil.
    public static func load(from defaults: UserDefaults = .standard) -> CreditSnapshot? {
        defaults.data(forKey: defaultsKey).flatMap { try? JSONDecoder().decode(CreditSnapshot.self, from: $0) }
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
    }
}

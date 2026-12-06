import Foundation

/// Usage credits ("extra usage"): money that covers you once plan limits are hit.
/// Amounts are in major units (e.g. dollars).
public struct CreditUsage: Sendable, Equatable {
    public let enabled: Bool
    public let used: Double
    /// Monthly cap; nil when the server reports no cap.
    public let limit: Double?
    /// Prepaid balance, when the account has one.
    public let balance: Double?
    public let currency: String
    public let percent: Double
    public let severity: Severity
    /// Why credits are off, when the server says. Only known reasons are kept.
    public let disabledReason: DisabledReason?

    public enum DisabledReason: String, Sendable, Equatable {
        case outOfCredits = "out_of_credits"
    }

    public init(enabled: Bool, used: Double, limit: Double?, balance: Double?,
                currency: String, percent: Double, severity: Severity,
                disabledReason: DisabledReason? = nil) {
        self.enabled = enabled
        self.used = used
        self.limit = limit
        self.balance = balance
        self.currency = currency
        self.percent = percent
        self.severity = severity
        self.disabledReason = enabled ? nil : disabledReason
    }

    /// Cap minus used, never below zero. Nil without a cap.
    public var remaining: Double? { limit.map { max($0 - used, 0) } }

    public func money(_ amount: Double, locale: Locale = .current) -> String {
        amount.formatted(.currency(code: currency).locale(locale))
    }

    /// "$120.49 of $150.00 used" / "$12.00 used" / "Out of credits" / "Off".
    public func usedText(locale: Locale = .current) -> String {
        guard enabled else { return disabledReason == .outOfCredits ? "Out of credits" : "Off" }
        if let limit { return "\(money(used, locale: locale)) of \(money(limit, locale: locale)) used" }
        return "\(money(used, locale: locale)) used"
    }

    /// "$29.51 left this month", plus the balance when there is one.
    public func detailText(locale: Locale = .current) -> String? {
        guard enabled else { return nil }
        var parts: [String] = []
        if let remaining { parts.append("\(money(remaining, locale: locale)) left this month") }
        if let balance { parts.append("Balance \(money(balance, locale: locale))") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension UsageParser {
    /// Reads `spend` (preferred) or `extra_usage`. Never throws: credits are optional and
    /// must never blank the limit bars. Returns nil when the response has neither block.
    public static func parseCredits(_ data: Data) -> CreditUsage? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if let spend = root["spend"] as? [String: Any], let c = fromSpend(spend) { return c }
        if let extra = root["extra_usage"] as? [String: Any], let c = fromExtraUsage(extra) { return c }
        return nil
    }

    private static func money(_ value: Any?) -> (amount: Double, currency: String?)? {
        guard let dict = value as? [String: Any], let minor = num(dict["amount_minor"]) else { return nil }
        let exp = num(dict["exponent"]) ?? 2
        return (minor / pow(10, exp), dict["currency"] as? String)
    }

    private static func fromSpend(_ s: [String: Any]) -> CreditUsage? {
        guard let used = money(s["used"]) else { return nil }
        let limit = money(s["limit"])
        let balance = money(s["balance"])?.amount
        let enabled = (s["enabled"] as? Bool) ?? true
        let derived = limit.map { $0.amount > 0 ? used.amount / $0.amount * 100 : 0 } ?? 0
        let percent = num(s["percent"]) ?? derived
        let sev = (s["severity"] as? String).flatMap(Severity.init(rawValue:)) ?? severity(forPercent: percent)
        let currency = used.currency ?? limit?.currency ?? "USD"
        return CreditUsage(enabled: enabled, used: used.amount, limit: limit?.amount, balance: balance,
                           currency: currency, percent: percent, severity: sev,
                           disabledReason: reason(s["disabled_reason"]))
    }

    private static func fromExtraUsage(_ e: [String: Any]) -> CreditUsage? {
        guard let usedMinor = num(e["used_credits"]) else { return nil }
        let scale = pow(10, num(e["decimal_places"]) ?? 2)
        let used = usedMinor / scale
        let limit = num(e["monthly_limit"]).map { $0 / scale }
        let enabled = (e["is_enabled"] as? Bool) ?? true
        let derived = limit.map { $0 > 0 ? used / $0 * 100 : 0 } ?? 0
        let percent = num(e["utilization"]) ?? derived
        return CreditUsage(enabled: enabled, used: used, limit: limit, balance: nil,
                           currency: (e["currency"] as? String) ?? "USD",
                           percent: percent, severity: severity(forPercent: percent),
                           disabledReason: reason(e["disabled_reason"]))
    }

    private static func reason(_ value: Any?) -> CreditUsage.DisabledReason? {
        (value as? String).flatMap(CreditUsage.DisabledReason.init(rawValue:))
    }

    private static func num(_ value: Any?) -> Double? {
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return n.doubleValue }
        return nil
    }
}

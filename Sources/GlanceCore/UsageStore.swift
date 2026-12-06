import Foundation
import Observation

public enum StoreStatus: Equatable, Sendable {
    case idle
    case ok
    case loginExpired
    case notSignedIn
    case offline
    case formatChanged
    case rateLimited
    case serverError
    case failed

    /// Login or format problems: the numbers cannot be trusted until the user acts.
    public var isHard: Bool {
        switch self {
        case .loginExpired, .notSignedIn, .formatChanged: return true
        default: return false
        }
    }

    /// User-facing message, nil when healthy.
    public var message: String? {
        switch self {
        case .idle, .ok: return nil
        case .loginExpired: return "Login expired. Open Claude Code to refresh."
        case .notSignedIn: return "Claude Code not signed in."
        case .offline: return "Offline, retrying."
        case .formatChanged: return "Usage format changed. Update the app."
        case .rateLimited: return "Rate limited, retrying later."
        case .serverError: return "Server error, retrying later."
        case .failed: return "Could not read usage, retrying."
        }
    }
}

/// App-level owner of polling and state. Pure logic: credentials, network and clock are injected.
@MainActor
@Observable
public final class UsageStore {
    public static let pollInterval: TimeInterval = 300
    public static let manualDebounce: TimeInterval = 10
    public static let backoffSteps: [TimeInterval] = [300, 600, 1200]

    public private(set) var limits: [UsageLimit] = []
    /// Usage credits from the same response; nil when the account reports none.
    public private(set) var credits: CreditUsage?
    /// Last capped credit figures seen for the signed-in account, kept across launches;
    /// shown greyed when credits are off. Nil when the account is unknown or the saved figures
    /// belong to another account.
    public var lastCredits: CreditSnapshot? {
        guard let saved = savedCredits, let account = currentAccount, saved.account == account else { return nil }
        return saved
    }
    private var savedCredits: CreditSnapshot?
    private var currentAccount: String?
    public private(set) var status: StoreStatus = .idle
    public private(set) var lastUpdated: Date?
    /// Seconds to wait before the next poll.
    public private(set) var nextInterval: TimeInterval = UsageStore.pollInterval

    /// Set when a newer release exists on GitHub. Nil when up to date, offline, or run without a bundle version.
    public private(set) var availableUpdate: ReleaseInfo?
    public static let updateFirstDelay: TimeInterval = 10
    public static let updateInterval: TimeInterval = 24 * 60 * 60

    private var lastAttempt: Date?
    private var updateLoop: Task<Void, Never>?
    private var lastManual: Date?
    private var failureStreak = 0
    private var isRefreshing = false
    private var loop: Task<Void, Never>?

    private let readCredentials: @Sendable () throws -> Credentials
    private let fetch: @Sendable (String) async throws -> Data
    private let now: @Sendable () -> Date
    private let defaults: UserDefaults
    private let account: @Sendable () -> String?

    public init(
        readCredentials: @escaping @Sendable () throws -> Credentials = { try CredentialReader.read() },
        fetch: @escaping @Sendable (String) async throws -> Data = { try await UsageClient().fetch(token: $0) },
        now: @escaping @Sendable () -> Date = { Date() },
        defaults: UserDefaults = .standard,
        account: @escaping @Sendable () -> String? = { AccountFingerprint.current() }
    ) {
        self.readCredentials = readCredentials
        self.fetch = fetch
        self.now = now
        self.defaults = defaults
        self.account = account
        self.savedCredits = CreditSnapshot.load(from: defaults)
        self.currentAccount = account()
    }

    public static let staleAfter: TimeInterval = 900

    public var isErroring: Bool { status != .ok && status != .idle }

    /// True when shown values should be dimmed and flagged: a hard error, no data at all while
    /// erroring, or data older than 15 minutes. A transient error with fresh data is not stale.
    public var isStale: Bool {
        guard isErroring else { return false }
        if status.isHard { return true }
        guard let t = lastUpdated else { return true }
        return now().timeIntervalSince(t) > UsageStore.staleAfter
    }
    public var valuesTrusted: Bool { !isStale }

    /// Top-of-popover message; hidden for transient errors while the data is still fresh.
    public var message: String? { isStale ? status.message : nil }

    /// Footer line, 12-hour lowercase am/pm regardless of system settings.
    public func footerText(timeZone: TimeZone = .current) -> String {
        guard let t = lastUpdated else { return "Not updated yet" }
        let time = ResetFormatter.clock(t, timeZone: timeZone)
        if !isErroring { return "Updated \(time)" }
        return "as of \(time)" + (isStale ? "" : " \u{00B7} retrying")
    }

    /// Severity worst across rows, for tinting.
    public var worstSeverity: Severity {
        if limits.contains(where: { $0.severity == .critical }) { return .critical }
        if limits.contains(where: { $0.severity == .warning }) { return .warning }
        return .normal
    }

    public var menuBarTitle: String {
        guard let session = limits.first(where: { $0.kind == .session }) else {
            return isStale ? "– ⚠" : "–"
        }
        let base = "\(Int(session.percent.rounded()))%"
        return isStale ? base + " ⚠" : base
    }

    // MARK: - Polling

    public func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                // Check a deadline every 5 s instead of sleeping the whole interval, so a
                // successful manual refresh during back-off brings 5-minute polling back at once.
                let due = self.lastAttempt.map { self.now().timeIntervalSince($0) >= self.nextInterval } ?? true
                if due { await self.refresh() }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    public func stop() {
        loop?.cancel()
        loop = nil
        updateLoop?.cancel()
        updateLoop = nil
    }

    /// First check after ~10 s, then every 24 h. Skipped when `localVersion` is "0.0.0" (swift run).
    public func startUpdateChecks(
        localVersion: String,
        firstDelay: TimeInterval = UsageStore.updateFirstDelay,
        interval: TimeInterval = UsageStore.updateInterval,
        check: @escaping @Sendable () async -> ReleaseInfo? = { await UpdateChecker.latest() }
    ) {
        guard updateLoop == nil, localVersion != "0.0.0" else { return }
        updateLoop = Task { [weak self] in
            try? await Task.sleep(for: .seconds(firstDelay))
            while !Task.isCancelled {
                await self?.runUpdateCheck(localVersion: localVersion, check: check)
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    func runUpdateCheck(localVersion: String, check: @Sendable () async -> ReleaseInfo?) async {
        if let info = await check(), UpdateChecker.isNewer(info.version, than: localVersion) {
            availableUpdate = info
        } else {
            availableUpdate = nil
        }
    }

    /// Manual Refresh button, debounced to once per 10 s.
    public func manualRefresh() async {
        let t = now()
        if let last = lastManual, t.timeIntervalSince(last) < UsageStore.manualDebounce { return }
        lastManual = t
        await refresh()
    }

    /// One fetch cycle. Updates state and `nextInterval`.
    public func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        lastAttempt = now()

        let creds: Credentials
        do {
            creds = try readCredentials()
        } catch CredentialError.notSignedIn {
            fail(.notSignedIn); return
        } catch {
            fail(.failed); return
        }
        if let exp = creds.expiresAt, exp <= now() {
            fail(.loginExpired); return
        }

        do {
            let data = try await fetch(creds.accessToken)
            let parsed = try UsageParser.parse(data)
            limits = parsed
            credits = UsageParser.parseCredits(data)
            currentAccount = account()
            // Only figures tied to a known account are saved, so a failed read never overwrites them.
            if let acct = currentAccount, let c = credits,
               let snapshot = CreditSnapshot(c, seenAt: now(), account: acct) {
                savedCredits = snapshot
                snapshot.save(to: defaults)
            }
            lastUpdated = now()
            status = .ok
            failureStreak = 0
            nextInterval = UsageStore.pollInterval
        } catch UsageFetchError.unauthorized {
            fail(.loginExpired)
        } catch UsageFetchError.rateLimited {
            fail(.rateLimited, backoff: true)
        } catch UsageFetchError.server {
            fail(.serverError, backoff: true)
        } catch UsageFetchError.offline {
            fail(.offline)
        } catch UsageParseError.formatChanged {
            fail(.formatChanged)
        } catch {
            fail(.failed)
        }
    }

    private func fail(_ s: StoreStatus, backoff: Bool = false) {
        status = s
        if backoff {
            let steps = UsageStore.backoffSteps
            nextInterval = steps[min(failureStreak, steps.count - 1)]
            failureStreak += 1
        } else {
            failureStreak = 0
            nextInterval = UsageStore.pollInterval
        }
    }
}

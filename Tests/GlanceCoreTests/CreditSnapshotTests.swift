import XCTest
@testable import GlanceCore

final class CreditSnapshotTests: XCTestCase {
    private let us = Locale(identifier: "en_US")
    private let utc = TimeZone(identifier: "UTC")!
    private let seen = Date(timeIntervalSince1970: 1_796_040_000) // 2026-11-30 12:00 UTC

    /// A fresh, empty defaults domain per call, so tests never touch the real app settings.
    static func scratchDefaults() -> UserDefaults {
        let name = "glance-tests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    private let onJSON = #"""
    {"limits":[{"kind":"session","percent":5,"severity":"normal","resets_at":null}],
     "spend":{"used":{"amount_minor":4250,"currency":"USD","exponent":2},
              "limit":{"amount_minor":5000,"currency":"USD","exponent":2},
              "percent":85,"severity":"warning","enabled":true}}
    """#

    private let outJSON = #"""
    {"limits":[{"kind":"session","percent":5,"severity":"normal","resets_at":null}],
     "spend":{"used":{"amount_minor":0,"currency":"USD","exponent":2},"limit":null,
              "enabled":false,"disabled_reason":"out_of_credits"}}
    """#

    func testSnapshotOnlyFromEnabledCappedCredits() throws {
        let on = try XCTUnwrap(UsageParser.parseCredits(Data(onJSON.utf8)))
        let snap = try XCTUnwrap(CreditSnapshot(on, seenAt: seen))
        XCTAssertEqual(snap.percent, 85, accuracy: 0.001)
        XCTAssertEqual(snap.usedText(locale: us), "$42.50 of $50.00 used")

        let off = try XCTUnwrap(UsageParser.parseCredits(Data(outJSON.utf8)))
        XCTAssertNil(CreditSnapshot(off, seenAt: seen))
        let uncapped = CreditUsage(enabled: true, used: 3, limit: nil, balance: nil,
                                   currency: "USD", percent: 0, severity: .normal)
        XCTAssertNil(CreditSnapshot(uncapped, seenAt: seen))
    }

    func testOffTextNamesReasonAndDate() {
        let snap = CreditSnapshot(used: 42.5, limit: 50, currency: "USD", seenAt: seen)
        XCTAssertEqual(snap.offText(status: "Out of credits", locale: us, timeZone: utc),
                       "Out of credits \u{00B7} as of Nov 30")
    }

    func testOverspendBarStaysFull() {
        XCTAssertEqual(CreditSnapshot(used: 60, limit: 50, currency: "USD", seenAt: seen).percent, 100)
    }

    func testSaveLoadRoundTripAndBadData() {
        let d = Self.scratchDefaults()
        XCTAssertNil(CreditSnapshot.load(from: d))
        let snap = CreditSnapshot(used: 1, limit: 2, currency: "EUR", seenAt: seen)
        snap.save(to: d)
        XCTAssertEqual(CreditSnapshot.load(from: d), snap)
        d.set(Data("junk".utf8), forKey: CreditSnapshot.defaultsKey)
        XCTAssertNil(CreditSnapshot.load(from: d))
    }

    func testFingerprintIsStableHashNotRawID() throws {
        let json = Data(#"{"oauthAccount":{"accountUuid":"acct-1","organizationUuid":"org-1","emailAddress":"x@y.z"}}"#.utf8)
        let fp = try XCTUnwrap(AccountFingerprint.fingerprint(fromClaudeJSON: json))
        XCTAssertEqual(fp.count, 64)
        XCTAssertFalse(fp.contains("acct-1"))
        XCTAssertEqual(fp, AccountFingerprint.fingerprint(fromClaudeJSON: json))
        let other = Data(#"{"oauthAccount":{"accountUuid":"acct-2","organizationUuid":"org-1"}}"#.utf8)
        XCTAssertNotEqual(fp, AccountFingerprint.fingerprint(fromClaudeJSON: other))
        XCTAssertNil(AccountFingerprint.fingerprint(fromClaudeJSON: Data("{}".utf8)))
    }

    /// Figures saved under one account are not shown to another.
    @MainActor
    func testOtherAccountDoesNotSeeSavedFigures() async {
        let d = Self.scratchDefaults()
        let creds: @Sendable () throws -> Credentials = { Credentials(accessToken: "t", expiresAt: nil) }
        let on = Data(onJSON.utf8), out = Data(outJSON.utf8)
        let seenAt = seen

        let a = UsageStore(readCredentials: creds, fetch: { _ in on }, now: { seenAt },
                           defaults: d, account: { "A" })
        await a.refresh()
        XCTAssertEqual(a.lastCredits?.account, "A")

        let b = UsageStore(readCredentials: creds, fetch: { _ in out }, now: { seenAt },
                           defaults: d, account: { "B" })
        XCTAssertNil(b.lastCredits)
        await b.refresh()
        XCTAssertNil(b.lastCredits)
    }

    /// Unknown account: nothing is saved or shown, and a good snapshot is never overwritten.
    @MainActor
    func testUnknownAccountNeitherSavesNorShows() async {
        let d = Self.scratchDefaults()
        let creds: @Sendable () throws -> Credentials = { Credentials(accessToken: "t", expiresAt: nil) }
        let on = Data(onJSON.utf8)
        let seenAt = seen

        let known = UsageStore(readCredentials: creds, fetch: { _ in on }, now: { seenAt },
                               defaults: d, account: { "A" })
        await known.refresh()

        let unknown = UsageStore(readCredentials: creds, fetch: { _ in on },
                                 now: { seenAt.addingTimeInterval(60) }, defaults: d, account: { nil })
        XCTAssertNil(unknown.lastCredits)
        await unknown.refresh()
        XCTAssertNil(unknown.lastCredits)
        XCTAssertEqual(CreditSnapshot.load(from: d)?.account, "A")
        XCTAssertEqual(CreditSnapshot.load(from: d)?.seenAt, seenAt)
    }

    /// Credits on → figures saved; a later launch with credits out still has them.
    @MainActor
    func testStoreRemembersFiguresAcrossRunOut() async throws {
        let d = Self.scratchDefaults()
        let creds: @Sendable () throws -> Credentials = { Credentials(accessToken: "t", expiresAt: nil) }
        let on = Data(onJSON.utf8), out = Data(outJSON.utf8)
        let seenAt = seen

        let first = UsageStore(readCredentials: creds, fetch: { _ in on }, now: { seenAt },
                               defaults: d, account: { "A" })
        XCTAssertNil(first.lastCredits)
        await first.refresh()
        XCTAssertEqual(first.lastCredits?.used, 42.5)

        let later = UsageStore(readCredentials: creds, fetch: { _ in out },
                               now: { seenAt.addingTimeInterval(86_400) }, defaults: d, account: { "A" })
        XCTAssertEqual(later.lastCredits?.limit, 50)
        await later.refresh()
        XCTAssertEqual(later.credits?.enabled, false)
        let kept = try XCTUnwrap(later.lastCredits)
        XCTAssertEqual(kept.used, 42.5)
        XCTAssertEqual(kept.seenAt, seenAt)
    }
}

import XCTest
@testable import GlanceCore

final class CreditTests: XCTestCase {
    private let us = Locale(identifier: "en_US")

    private let spendJSON = #"""
    {"limits":[{"kind":"session","percent":5,"severity":"normal","resets_at":null}],
     "spend":{"used":{"amount_minor":4250,"currency":"USD","exponent":2},
              "limit":{"amount_minor":5000,"currency":"USD","exponent":2},
              "percent":85,"severity":"warning","enabled":true,"balance":null},
     "extra_usage":{"is_enabled":true,"monthly_limit":9999,"used_credits":1,"utilization":1,"currency":"USD","decimal_places":2}}
    """#

    func testSpendBlockPreferred() throws {
        let c = try XCTUnwrap(UsageParser.parseCredits(Data(spendJSON.utf8)))
        XCTAssertTrue(c.enabled)
        XCTAssertEqual(c.used, 42.5, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(c.limit), 50, accuracy: 0.001)
        XCTAssertNil(c.balance)
        XCTAssertEqual(c.percent, 85)
        XCTAssertEqual(c.severity, .warning)
        XCTAssertEqual(c.usedText(locale: us), "$42.50 of $50.00 used")
        XCTAssertEqual(c.detailText(locale: us), "$7.50 left this month")
    }

    func testExtraUsageFallback() throws {
        let json = #"{"extra_usage":{"is_enabled":true,"monthly_limit":10000,"used_credits":9500.0,"utilization":95.0,"currency":"USD","decimal_places":2}}"#
        let c = try XCTUnwrap(UsageParser.parseCredits(Data(json.utf8)))
        XCTAssertEqual(c.used, 95, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(c.limit), 100, accuracy: 0.001)
        XCTAssertEqual(c.severity, .critical)
        XCTAssertEqual(c.usedText(locale: us), "$95.00 of $100.00 used")
    }

    func testOverCapShowsZeroLeft() throws {
        let json = #"{"spend":{"used":{"amount_minor":5100,"currency":"USD","exponent":2},"limit":{"amount_minor":5000,"currency":"USD","exponent":2},"percent":100,"severity":"critical","enabled":true}}"#
        let c = try XCTUnwrap(UsageParser.parseCredits(Data(json.utf8)))
        XCTAssertEqual(c.detailText(locale: us), "$0.00 left this month")
    }

    func testBalanceAndNoCap() throws {
        let json = #"{"spend":{"used":{"amount_minor":300,"currency":"USD","exponent":2},"limit":null,"balance":{"amount_minor":1200,"currency":"USD","exponent":2},"enabled":true}}"#
        let c = try XCTUnwrap(UsageParser.parseCredits(Data(json.utf8)))
        XCTAssertNil(c.limit)
        XCTAssertEqual(c.usedText(locale: us), "$3.00 used")
        XCTAssertEqual(c.detailText(locale: us), "Balance $12.00")
    }

    func testDisabledShowsOff() throws {
        let json = #"{"spend":{"used":{"amount_minor":0,"currency":"USD","exponent":2},"limit":null,"enabled":false}}"#
        let c = try XCTUnwrap(UsageParser.parseCredits(Data(json.utf8)))
        XCTAssertEqual(c.usedText(locale: us), "Off")
        XCTAssertNil(c.detailText(locale: us))
    }

    /// Shape of a real response from an account whose credits ran out (all values zero/null).
    func testOutOfCreditsShowsReason() throws {
        let json = #"""
        {"spend":{"used":{"amount_minor":0,"currency":"USD","exponent":2},"limit":null,"percent":0,
                  "severity":"normal","enabled":false,"disabled_reason":"out_of_credits","cap":null,
                  "balance":null,"auto_reload":null,"can_purchase_credits":false,"can_toggle":false},
         "extra_usage":{"is_enabled":false,"monthly_limit":null,"used_credits":null,"utilization":null,
                        "currency":"USD","decimal_places":2,"disabled_reason":"out_of_credits"}}
        """#
        let c = try XCTUnwrap(UsageParser.parseCredits(Data(json.utf8)))
        XCTAssertFalse(c.enabled)
        XCTAssertEqual(c.disabledReason, .outOfCredits)
        XCTAssertEqual(c.usedText(locale: us), "Out of credits")
        XCTAssertNil(c.detailText(locale: us))
    }

    func testUnknownDisabledReasonFallsBackToOff() throws {
        let json = #"{"extra_usage":{"is_enabled":false,"monthly_limit":null,"used_credits":0,"currency":"USD","decimal_places":2,"disabled_reason":"something_new"}}"#
        let c = try XCTUnwrap(UsageParser.parseCredits(Data(json.utf8)))
        XCTAssertNil(c.disabledReason)
        XCTAssertEqual(c.usedText(locale: us), "Off")
    }

    func testMissingOrNullBlocksGiveNil() {
        for s in [#"{"limits":[]}"#, #"{"spend":null,"extra_usage":null}"#, "not json", #"{"spend":{"used":"x"}}"#] {
            XCTAssertNil(UsageParser.parseCredits(Data(s.utf8)), s)
        }
    }

    @MainActor
    func testStoreExposesCreditsAndLimitsStillParse() async {
        let data = Data(spendJSON.utf8)
        let store = UsageStore(
            readCredentials: { Credentials(accessToken: "t", expiresAt: nil) },
            fetch: { _ in data },
            now: { Date(timeIntervalSince1970: 1_800_000_000) },
            defaults: CreditSnapshotTests.scratchDefaults()
        )
        await store.refresh()
        XCTAssertEqual(store.status, .ok)
        XCTAssertEqual(store.limits.count, 1)
        XCTAssertEqual(try XCTUnwrap(store.credits).percent, 85)
        // Credits never tint the menu bar: only limit bars count.
        XCTAssertEqual(store.worstSeverity, .normal)
    }
}

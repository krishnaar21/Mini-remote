import StoreKit
import StoreKitTest
import XCTest
@testable import MiniRemote

final class AccessTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private let day = 86_400.0

    func testTrialRunsThreeDaysThenLocks() {
        let end = start.addingTimeInterval(3 * day)
        XCTAssertEqual(Access.of(trialStart: nil, owned: false), .fresh)
        XCTAssertEqual(Access.of(trialStart: start, owned: false, now: start), .trial(until: end))
        XCTAssertEqual(Access.of(trialStart: start, owned: false, now: end.addingTimeInterval(-1)), .trial(until: end))
        XCTAssertEqual(Access.of(trialStart: start, owned: false, now: end), .ended)
        XCTAssertEqual(Access.of(trialStart: start, owned: true, now: end.addingTimeInterval(day)), .owned)
        XCTAssertTrue(Access.fresh.locked && Access.ended.locked)
        XCTAssertFalse(Access.checking.locked || Access.owned.locked || Access.trial(until: end).locked)
    }

    func testTimeLeft() {
        func left(_ s: Double) -> String { Access.left(until: start.addingTimeInterval(s), now: start) }
        XCTAssertEqual(left(3 * day), "3 days left")
        XCTAssertEqual(left(1.2 * day), "2 days left")
        XCTAssertEqual(left(day), "1 day left")
        XCTAssertEqual(left(5 * 3_600), "5 hours left")
        XCTAssertEqual(left(3_600), "1 hour left")
        XCTAssertEqual(left(60), "Less than an hour left")
    }
}

/** Real StoreKit calls against the local test store. */
@MainActor
final class ShopTests: XCTestCase {
    func testTrialThenPurchaseThenRefund() async throws {
        let store = try SKTestSession(configurationFileNamed: "MiniRemote")
        store.resetToDefaultState(); store.clearTransactions(); store.disableDialogs = true
        defer { store.clearTransactions() }
        let shop = Shop()
        // The test store takes a moment to replace the real one: ask until it answers.
        for _ in 0..<40 where shop.price == nil { await shop.load(); try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertEqual(shop.price, "$2.00")
        await shop.refresh()
        XCTAssertEqual(shop.access, .fresh)

        await shop.startTrial()
        XCTAssertNil(shop.note)
        guard case .trial(let end) = shop.access else { return XCTFail("\(shop.access)") }
        XCTAssertEqual(end.timeIntervalSinceNow, 3 * 86_400, accuracy: 120)

        // A reinstall: a new Shop finds the same trial, not a new one.
        let again = Shop()
        await again.refresh()
        XCTAssertEqual(again.access, shop.access)

        await shop.buyFull()
        XCTAssertEqual(shop.access, .owned)

        let t = try XCTUnwrap(store.allTransactions().first { $0.productIdentifier == Shop.fullId })
        try store.refundTransaction(identifier: t.identifier)
        for _ in 0..<40 where shop.access == .owned { try await Task.sleep(nanoseconds: 50_000_000); await shop.refresh() }
        XCTAssertEqual(shop.access, .trial(until: end))
    }
}

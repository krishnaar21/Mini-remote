import StoreKit
import StoreKitTest
import XCTest
@testable import MiniRemote

/** Real StoreKit calls against the local test store. */
@MainActor
final class TipsTests: XCTestCase {
    private var store: SKTestSession!

    override func setUp() async throws {
        store = try SKTestSession(configurationFileNamed: "MiniRemote")
        store.resetToDefaultState(); store.clearTransactions(); store.disableDialogs = true
    }
    override func tearDown() async throws { store.clearTransactions() }

    /** The test store takes a moment to replace the real one: ask until it answers. */
    private func loaded() async throws -> Tips {
        let tips = Tips()
        for _ in 0..<40 { await tips.load(); if !tips.pretend { break }; try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertFalse(tips.pretend)
        return tips
    }

    func testEachTipCanBePaidAgainAndIsFinished() async throws {
        let tips = try await loaded()
        XCTAssertEqual(Tips.ids.map { tips.price($0) }, ["$1.00", "$2.00", "$5.00"])
        for id in Tips.ids + [Tips.ids[1]] {
            await tips.pay(id)
            XCTAssertNil(tips.note); XCTAssertTrue(tips.thanked); XCTAssertNil(tips.paying)
        }
        XCTAssertEqual(store.allTransactions().count, 4)
        for await r in Transaction.unfinished { XCTFail("left unfinished: \(r)") }
    }

    func testPriceUsesTheStoreCountrysCurrency() async throws {
        store.storefront = "IND"; store.locale = Locale(identifier: "en_IN")
        let tips = Tips()
        for _ in 0..<40 { await tips.load(); if tips.price(Tips.ids[1])?.contains("₹") == true { break }; try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertTrue(tips.price(Tips.ids[1])?.contains("₹") == true, tips.price(Tips.ids[1]) ?? "no price")
    }

    func testAskToBuyWaitsWithoutThanking() async throws {
        store.askToBuyEnabled = true
        let tips = try await loaded()
        await tips.pay(Tips.ids[0])
        XCTAssertFalse(tips.thanked); XCTAssertNotNil(tips.note)
    }
}

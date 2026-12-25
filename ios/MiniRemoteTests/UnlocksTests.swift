import StoreKit
import StoreKitTest
import XCTest
@testable import MiniRemote

final class LevelTests: XCTestCase {
    private func look(_ c: String, _ a: String, _ t: String, _ hex: String) -> Settings {
        var s = Settings(); s.controlStyle = c; s.appsIn = a; s.theme = t; s.accentHex = hex; return s
    }

    func testDefaultsAreFree() { XCTAssertEqual(Settings().allowed(.free), Settings()) }

    func testWhatEachLevelOpens() {
        let touch = look("touch", "home", "light", "0A84FF"), pad = look("trackpad", "home", "navy", "30D158")
        XCTAssertEqual(touch.allowed(.free), Settings())
        XCTAssertEqual(pad.allowed(.free), Settings())
        XCTAssertEqual(touch.allowed(.one), look("dial", "home", "dark", "FF453A"))
        XCTAssertEqual(pad.allowed(.one), look("trackpad", "home", "dark", "FF453A"))
        XCTAssertEqual(touch.allowed(.two), touch)
        XCTAssertEqual(touch.allowed(.five), touch)
        XCTAssertFalse(Level.two >= Level.backup); XCTAssertTrue(Level.five >= Level.backup)
    }

    func testMovingUpCostsTheDifference() {
        XCTAssertEqual(Level.two.toBuy(from: .free), "com.krishna.miniremote.unlock2")
        XCTAssertEqual(Level.two.toBuy(from: .one), "com.krishna.miniremote.upgrade1to2")
        XCTAssertEqual(Level.five.toBuy(from: .two), "com.krishna.miniremote.upgrade2to5")
        XCTAssertNil(Level.one.toBuy(from: .two)); XCTAssertNil(Level.five.toBuy(from: .five))
    }

    func testTheButtonBuysThePickedLevel() {
        XCTAssertEqual(Level.chosen(nil, of: [.one, .two, .five]), .one)
        XCTAssertEqual(Level.chosen(.five, of: [.one, .two, .five]), .five)
        // Opened from a locked choice, or once the picked one is owned: the first that's left.
        XCTAssertEqual(Level.chosen(nil, of: [.two, .five]), .two)
        XCTAssertEqual(Level.chosen(.one, of: [.two, .five]), .two)
        XCTAssertNil(Level.chosen(.five, of: []))
    }

    func testWhatPurchasesAddUpTo() {
        func level(_ ids: String...) -> Level { .of(owned: Set(ids.map { "com.krishna.miniremote." + $0 })) }
        XCTAssertEqual(level(), .free)
        XCTAssertEqual(level("unlock1", "upgrade1to2"), .two)
        XCTAssertEqual(level("unlock1", "upgrade1to5"), .five)
        XCTAssertEqual(level("unlock1", "upgrade1to2", "upgrade2to5"), .five)
        XCTAssertEqual(level("unlock2", "upgrade2to5"), .five)
        // An upgrade whose first purchase was refunded.
        XCTAssertEqual(level("upgrade1to5"), .free)
        XCTAssertEqual(level("unlock1", "upgrade2to5"), .one)
    }

    func testLockedChoicesAreKeptUntilPaidFor() {
        let saved = look("touch", "home", "light", "0A84FF"), inUse = saved.allowed(.free)
        var new = inUse; new.haptics = false
        let after = saved.keeping(new, inUse: inUse)
        XCTAssertFalse(after.haptics)
        XCTAssertEqual(after.controlStyle, "touch"); XCTAssertEqual(after.theme, "light")
    }
}

/** Real StoreKit calls against the local test store. */
@MainActor
final class UnlocksTests: XCTestCase {
    private var store: SKTestSession!

    override func setUp() async throws {
        store = try SKTestSession(configurationFileNamed: "MiniRemote")
        store.resetToDefaultState(); store.clearTransactions(); store.disableDialogs = true
    }
    override func tearDown() async throws { store.clearTransactions(); UserDefaults.standard.removeObject(forKey: "level") }

    /** The test store takes a moment to replace the real one: ask until it answers. */
    private func loaded(_ ok: @MainActor (Unlocks) -> Bool = { !$0.pretend }) async throws -> Unlocks {
        let shop = Unlocks()
        for _ in 0..<40 { await shop.load(); if ok(shop) { break }; try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertTrue(ok(shop))
        await shop.refresh()
        return shop
    }

    func testBuyUpThenRefund() async throws {
        let shop = try await loaded()
        XCTAssertEqual(Level.paid.map { shop.price($0) }, ["$1.00", "$2.00", "$5.00"])
        XCTAssertEqual(shop.level, .free)
        await shop.buy(.one); XCTAssertEqual(shop.level, .one)
        XCTAssertEqual(shop.price(.two), "$1.00"); XCTAssertEqual(shop.price(.five), "$4.00")
        await shop.buy(.five); XCTAssertEqual(shop.level, .five)
        // A reinstall finds it again.
        let again = Unlocks(); await again.refresh(); XCTAssertEqual(again.level, .five)
        let t = try XCTUnwrap(store.allTransactions().first { $0.productIdentifier == Level.upgradeID(.one, .five) })
        try store.refundTransaction(identifier: t.identifier)
        for _ in 0..<40 where shop.level == .five { try await Task.sleep(nanoseconds: 50_000_000); await shop.refresh() }
        XCTAssertEqual(shop.level, .one)
    }

    func testPriceUsesTheStoreCountrysCurrency() async throws {
        store.storefront = "IND"; store.locale = Locale(identifier: "en_IN")
        _ = try await loaded { $0.price(.two)?.contains("₹") == true }
    }

    func testAskToBuyWaitsWithoutUnlocking() async throws {
        store.askToBuyEnabled = true
        let shop = try await loaded()
        await shop.buy(.two)
        XCTAssertEqual(shop.level, .free); XCTAssertNotNil(shop.note)
    }
}

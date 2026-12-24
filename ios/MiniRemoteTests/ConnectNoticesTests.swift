import XCTest
@testable import MiniRemote

final class ConnectNoticesTests: XCTestCase {
    private var n = ConnectNotices()
    override func setUp() { n = ConnectNotices() }

    private func fail(_ at: Double, tv: String = "a", msg: String = "off", byUser: Bool = false, needsUser: Bool = false) -> Bool {
        n.shouldShow(tv, msg, byUser: byUser, needsUser: needsUser, now: Date(timeIntervalSince1970: at))
    }

    func testAutomaticChecksStayQuiet() { for i in 0..<5 { XCTAssertFalse(fail(Double(i) * 100)) } }

    func testAskingAlwaysAnswers() { for i in 0..<3 { XCTAssertTrue(fail(Double(i), byUser: true)) } }

    func testKeyPressesTellOnceAMinute() {
        n.keyPressed(); XCTAssertTrue(fail(0))
        n.keyPressed(); XCTAssertFalse(fail(5))
        n.keyPressed(); XCTAssertTrue(fail(60))
    }

    func testSomethingToFixShowsOnceUntilConnected() {
        XCTAssertTrue(fail(0, msg: "pair", needsUser: true))
        XCTAssertFalse(fail(200, msg: "pair", needsUser: true))
        n.connected()
        XCTAssertTrue(fail(300, msg: "pair", needsUser: true))
    }
}

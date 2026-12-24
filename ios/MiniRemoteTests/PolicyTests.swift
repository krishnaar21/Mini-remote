import XCTest
@testable import MiniRemote

/** The policy bundled with the app must be there and read as plain text, with no Markdown left showing. */
final class PolicyTests: XCTestCase {
    func testBundledPolicyReadsAsPlainText() {
        XCTAssertGreaterThan(Policy.blocks.filter { $0.kind == .head }.count, 5)
        XCTAssertEqual(Policy.blocks.first?.kind, .note)
        for b in Policy.blocks {
            let t = String(Policy.styled(b.text, strong: .red).characters)
            for mark in ["**", "`", "](", "#", "|"] { XCTAssertFalse(t.contains(mark), t) }
        }
    }
}

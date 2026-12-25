import Observation
import XCTest
@testable import MiniRemote

/** Changing the theme with a sheet open must reach every view that shows a colour. */
final class LookTests: XCTestCase {
    override func tearDown() { Look.p = Palettes.dark }

    func testReadingAColourIsToldWhenTheLookChanges() {
        var told = false
        withObservationTracking { _ = T.ink } onChange: { told = true }
        Look.p = Palettes.light
        XCTAssertFalse(told, "The palette is set while a view is drawn, so that alone must not tell anyone")
        Look.changed()
        XCTAssertTrue(told)
        XCTAssertEqual(Look.p, Palettes.light)
    }

    func testAutoFollowsTheIPhoneAndTheOthersDoNot() {
        XCTAssertEqual(Palettes.resolve("auto", dark: false), Palettes.light)
        XCTAssertEqual(Palettes.resolve("auto", dark: true), Palettes.dark)
        XCTAssertEqual(Palettes.style("auto"), .unspecified)
        XCTAssertEqual(Palettes.style("light"), .light)
        XCTAssertEqual(Palettes.style("dark"), .dark)
        XCTAssertEqual(Palettes.style("navy"), .dark)
    }
}

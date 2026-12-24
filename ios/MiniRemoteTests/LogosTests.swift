import XCTest
@testable import MiniRemote

final class LogosTests: XCTestCase {
    private let page = URL(string: "https://www.example.com/in/")!

    func testTouchIconsFirstThenLargeIcons() {
        let html = """
            <link rel="stylesheet" href="/a.css"><link rel="icon" sizes="32x32" href="/i32.png">
            <link rel='icon' sizes='192x192' href='i192.png'/>
            <LINK href=/t.png rel=apple-touch-icon>
            <link rel="apple-touch-icon" sizes="180x180" href="//cdn.example.com/t180.png?a=1&amp;b=2">
            """
        XCTAssertEqual(Logos.iconLinks(html, page: page).map(\.absoluteString),
                       ["https://cdn.example.com/t180.png?a=1&b=2", "https://www.example.com/t.png", "https://www.example.com/in/i192.png"])
    }

    func testNeverPlainHttpOrOtherSchemes() {
        XCTAssertEqual(Logos.iconLinks(#"<link rel="apple-touch-icon" href="http://example.com/t.png"><link rel="apple-touch-icon" href="data:image/png;base64,AA">"#, page: page), [])
    }

    func testNamesOnShortLines() {
        XCTAssertEqual(Logos.nameLines("Prime Video"), ["Prime", "Video"])
        XCTAssertEqual(Logos.nameLines("JioHotstar"), ["Jio", "Hotstar"])
        XCTAssertEqual(Logos.nameLines("SonyLIV"), ["Sony", "LIV"])
        XCTAssertEqual(Logos.nameLines("ZEE5"), ["ZEE5"])
        XCTAssertEqual(Logos.nameLines("The Roku Channel"), ["The Roku", "Channel"])
        XCTAssertNil(Logos.nameLines("Extraordinarily long"))
        XCTAssertNil(Logos.nameLines(" "))
    }
}

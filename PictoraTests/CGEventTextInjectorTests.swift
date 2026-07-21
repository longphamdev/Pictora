import XCTest
@testable import Pictora

final class CGEventTextInjectorTests: XCTestCase {
    func testUTF16BufferPreservesExtendedGraphemeClusters() {
        let values = [
            "A",
            "é",
            "e\u{301}",
            "漢",
            "😀",
            "🇻🇳",
            "👍🏽",
            "👩🏽‍💻",
            "\n",
            "\t"
        ]

        for value in values {
            let character = try! XCTUnwrap(value.first)
            XCTAssertEqual(CGEventTextInjector.utf16Buffer(for: character), Array(value.utf16), value)
        }
    }
}

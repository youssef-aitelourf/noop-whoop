import XCTest
@testable import NoopCore

final class TypedTextTests: XCTestCase {
    func testReturnInTheMiddleAddsNoSpace() {
        XCTAssertEqual(TypedText.withoutLineBreaks("deux \nœufs", previous: "deux œufs"), "deux œufs")
        XCTAssertEqual(TypedText.withoutLineBreaks("ban\nane", previous: "banane"), "banane")
        XCTAssertEqual(TypedText.withoutLineBreaks("banane\n", previous: "banane"), "banane")
    }

    func testPastedLinesAreJoinedWithOneSpace() {
        XCTAssertEqual(TypedText.withoutLineBreaks("deux œufs \n\n une banane\n", previous: ""), "deux œufs une banane")
    }
}

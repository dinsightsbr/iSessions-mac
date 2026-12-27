import XCTest
@testable import iSessions

final class ISO8601Tests: XCTestCase {
    func testZuluWithoutFraction() throws {
        let date = try XCTUnwrap(ISO8601.parse("2026-01-01T05:00:00Z"))
        XCTAssertEqual(date.timeIntervalSince1970, 1_767_243_600, accuracy: 0.001)
    }

    func testOffsetWithSixFractionalDigits() throws {
        let date = try XCTUnwrap(ISO8601.parse("2026-01-01T04:59:59.900000+00:00"))
        XCTAssertEqual(date.timeIntervalSince1970, 1_767_243_599.9, accuracy: 0.01)
    }

    func testMillisecondFraction() throws {
        let date = try XCTUnwrap(ISO8601.parse("2026-01-01T05:00:00.500Z"))
        XCTAssertEqual(date.timeIntervalSince1970, 1_767_243_600.5, accuracy: 0.001)
    }

    func testEpochNumbers() throws {
        let seconds = try XCTUnwrap(ISO8601.parse(NSNumber(value: 1_789_000_000)))
        XCTAssertEqual(seconds.timeIntervalSince1970, 1_789_000_000, accuracy: 0.001)
        let millis = try XCTUnwrap(ISO8601.parse(NSNumber(value: 1_789_000_000_000)))
        XCTAssertEqual(millis.timeIntervalSince1970, 1_789_000_000, accuracy: 0.001)
    }

    func testInvalidValues() {
        XCTAssertNil(ISO8601.parse(nil))
        XCTAssertNil(ISO8601.parse(""))
        XCTAssertNil(ISO8601.parse("not a date"))
        XCTAssertNil(ISO8601.parse(NSNull()))
    }

    func testRoundTrip() throws {
        let original = Date(timeIntervalSince1970: 1_767_243_599)
        let text = ISO8601.string(original)
        XCTAssertEqual(text, "2026-01-01T04:59:59Z")
        XCTAssertEqual(ISO8601.parse(text), original)
    }
}

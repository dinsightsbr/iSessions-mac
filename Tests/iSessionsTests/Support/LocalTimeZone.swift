import XCTest
@testable import iSessions

extension XCTestCase {
    /// Runs the rest of the test as a Mac in that zone, whatever the zone of this one.
    func useTimeZone(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let zone = TimeZone(identifier: identifier) else {
            return XCTFail("fuso desconhecido: \(identifier)", file: file, line: line)
        }
        let previous = LocalTime.timeZone
        LocalTime.timeZone = zone
        addTeardownBlock { LocalTime.timeZone = previous }
    }
}

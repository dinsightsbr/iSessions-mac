import XCTest
@testable import iSessions

final class LocalTimeTests: XCTestCase {
    // 2026-10-14 (Wednesday) 13:00:00 UTC: 10:00 in São Paulo (UTC-3), 22:00 in Tokyo (UTC+9).
    private let now = Date(timeIntervalSince1970: 1_791_982_800)

    override func setUp() {
        super.setUp()
        useTimeZone("America/Sao_Paulo")
    }

    // MARK: Time zone

    func testTheSameInstantFollowsTheZoneOfTheMac() {
        XCTAssertEqual(LocalTime.time(now), "10:00")
        useTimeZone("Asia/Tokyo")
        XCTAssertEqual(LocalTime.time(now), "22:00")
        useTimeZone("Asia/Kolkata")
        XCTAssertEqual(LocalTime.time(now), "18:30")
        useTimeZone("America/Sao_Paulo")
        XCTAssertEqual(LocalTime.time(now), "10:00", "voltar ao fuso anterior não pode usar o formatador do outro")
    }

    func testTheDayTurnsAtTheMidnightOfTheMac() {
        let reset = now.addingTimeInterval(4.5 * 3600)      // 17:30 UTC
        let later = now.addingTimeInterval(12 * 3600)       // 01:00 UTC of the 15th
        XCTAssertEqual(LocalTime.dayTime(reset, now: now), "hoje 14:30")
        XCTAssertEqual(LocalTime.dayTime(later, now: now), "hoje 22:00")
        XCTAssertEqual(LocalTime.compactDayTime(later, now: now), "22:00")

        useTimeZone("Asia/Tokyo")
        XCTAssertEqual(LocalTime.dayTime(reset, now: now), "amanhã 02:30")
        XCTAssertEqual(LocalTime.dayTime(later, now: now), "amanhã 10:00")
        XCTAssertEqual(LocalTime.compactDayTime(later, now: now), "qui 10:00")
        XCTAssertEqual(LocalTime.dayTime(now.addingTimeInterval(2 * 3600 - 1), now: now), "hoje 23:59")
        XCTAssertEqual(LocalTime.dayTime(now.addingTimeInterval(2 * 3600), now: now), "amanhã 00:00")
    }

    func testWeekdayAndDateFollowTheZoneInPortuguese() {
        let lateEvening = now.addingTimeInterval(12 * 3600)
        XCTAssertEqual(LocalTime.weekday(lateEvening), "qua")
        XCTAssertEqual(LocalTime.dayMonth(lateEvening), "14/10")
        useTimeZone("Asia/Tokyo")
        XCTAssertEqual(LocalTime.weekday(lateEvening), "qui")
        XCTAssertEqual(LocalTime.dayMonth(lateEvening), "15/10")
    }

    func testHistoryTicksAreMidnightsOfTheZone() {
        for zone in ["America/Sao_Paulo", "Asia/Tokyo"] {
            useTimeZone(zone)
            let week = now.addingTimeInterval(-7 * 86_400)...now
            let ticks = HistoryRange.week.ticks(in: week)
            XCTAssertGreaterThanOrEqual(ticks.count, 6, zone)
            XCTAssertEqual(Set(ticks.map { LocalTime.time($0) }), ["00:00"], zone)
        }
    }

    /// The clocks of New York go back one hour on 2026-11-01, in the middle of this range.
    func testHistoryTicksStayRoundAcrossADaylightSavingChange() throws {
        useTimeZone("America/New_York")
        let end = try XCTUnwrap(ISO8601.parse("2026-11-02T01:00:00Z"))
        let ticks = HistoryRange.day.ticks(in: end.addingTimeInterval(-86_400)...end)
        XCTAssertEqual(ticks.map(HistoryRange.day.axisLabel(for:)), ["00:00", "06:00", "12:00", "18:00"])
    }

    // MARK: Text

    func testDayTimeTomorrow() {
        let reset = now.addingTimeInterval(23 * 3600)
        XCTAssertEqual(LocalTime.dayTime(reset, now: now), "amanhã 09:00")
    }

    func testDayTimeWithinWeekUsesWeekday() {
        let reset = now.addingTimeInterval(3 * 86_400)
        let text = LocalTime.dayTime(reset, now: now)
        XCTAssertTrue(text.hasSuffix("10:00"), text)
        XCTAssertFalse(text.contains("hoje"))
        XCTAssertFalse(text.contains("/"), "menos de 6 dias mostra o dia da semana, não a data")
    }

    func testDayTimeFarAwayUsesDate() {
        let reset = now.addingTimeInterval(10 * 86_400)
        XCTAssertEqual(LocalTime.dayTime(reset, now: now), "24/10 10:00")
    }

    func testCountdown() {
        XCTAssertEqual(LocalTime.countdown(to: now.addingTimeInterval(4.5 * 3600 + 13 * 60), from: now), "em 4h 43min")
        XCTAssertEqual(LocalTime.countdown(to: now.addingTimeInterval(3 * 86_400 + 4 * 3600), from: now), "em 3d 4h")
        XCTAssertEqual(LocalTime.countdown(to: now.addingTimeInterval(5 * 60), from: now), "em 5min")
        XCTAssertEqual(LocalTime.countdown(to: now.addingTimeInterval(-10), from: now), "agora")
    }

    func testDuration() {
        XCTAssertEqual(LocalTime.duration(5 * 60), "5min")
        XCTAssertEqual(LocalTime.duration(2 * 3600 + 13 * 60), "2h 13min")
        XCTAssertEqual(LocalTime.duration(3 * 86_400 + 4 * 3600), "3d 4h")
    }

    func testDurationMinimumIsOneMinute() {
        XCTAssertEqual(LocalTime.duration(0), "1min")
        XCTAssertEqual(LocalTime.duration(20), "1min")
        XCTAssertEqual(LocalTime.duration(-300), "1min", "intervalo negativo não vira texto negativo")
    }

    func testDurationDropsSecondsAndZeroParts() {
        XCTAssertEqual(LocalTime.duration(3600), "1h 0min")
        XCTAssertEqual(LocalTime.duration(86_400), "1d 0h")
        XCTAssertEqual(LocalTime.duration(90), "1min", "segundos extras são descartados")
    }

    func testCompactDayTimeTodayShowsOnlyTime() {
        let date = now.addingTimeInterval(6 * 3600 + 40 * 60)
        XCTAssertEqual(LocalTime.compactDayTime(date, now: now), "16:40")
    }

    func testCompactDayTimeWithinWeekUsesWeekday() {
        let date = now.addingTimeInterval(3 * 86_400)
        XCTAssertEqual(LocalTime.compactDayTime(date, now: now), "sáb 10:00")
    }

    func testCompactDayTimeTomorrowUsesWeekdayNotAmanha() {
        let date = now.addingTimeInterval(23 * 3600)
        XCTAssertEqual(LocalTime.compactDayTime(date, now: now), "qui 09:00")
    }

    func testCompactDayTimeFarAwayUsesDate() {
        let boundary = now.addingTimeInterval(6 * 86_400)
        XCTAssertEqual(LocalTime.compactDayTime(boundary, now: now), "20/10 10:00", "6 dias ou mais usa a data")
        XCTAssertEqual(LocalTime.compactDayTime(now.addingTimeInterval(10 * 86_400), now: now), "24/10 10:00")
    }

    func testShortCountdown() {
        XCTAssertEqual(LocalTime.shortCountdown(to: now.addingTimeInterval(2 * 3600 + 13 * 60 + 40), from: now), "2h13")
        XCTAssertEqual(LocalTime.shortCountdown(to: now.addingTimeInterval(4 * 3600 + 5 * 60), from: now), "4h05")
        XCTAssertEqual(LocalTime.shortCountdown(to: now.addingTimeInterval(5 * 3600), from: now), "5h00")
        XCTAssertEqual(LocalTime.shortCountdown(to: now.addingTimeInterval(47 * 60 + 59), from: now), "47min")
        XCTAssertEqual(LocalTime.shortCountdown(to: now.addingTimeInterval(20), from: now), "1min", "nunca mostra 0min")
    }

    func testAgo() {
        XCTAssertEqual(LocalTime.ago(now.addingTimeInterval(-10), now: now), "agora mesmo")
        XCTAssertEqual(LocalTime.ago(now.addingTimeInterval(-2 * 60), now: now), "há 2 min")
        XCTAssertEqual(LocalTime.ago(now.addingTimeInterval(-65 * 60), now: now), "há 1 h 5 min")
        XCTAssertEqual(LocalTime.ago(now.addingTimeInterval(-2 * 86_400), now: now), "há 2 d")
    }

    func testPercentText() {
        XCTAssertEqual(42.0.percentText, "42%")
        XCTAssertEqual(42.37.percentText, "42.4%")
        XCTAssertEqual(100.0.percentText, "100%")
        XCTAssertEqual(0.0.percentText, "0%")
    }
}

final class LocalTimeDefaultTests: XCTestCase {
    func testTheAppUsesTheZoneOfTheSystem() {
        XCTAssertEqual(LocalTime.timeZone, .autoupdatingCurrent)
        XCTAssertEqual(LocalTime.calendar.timeZone.identifier, TimeZone.current.identifier)
        XCTAssertEqual(LocalTime.locale.identifier, "pt_BR")
    }
}

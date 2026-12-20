import XCTest
@testable import Geusaie

/// 저녁 메뉴 알림 — 오늘 그 시각이 지났으면 내일, 이틀 연속 같은 요리를 권하지 않는다.
final class ComebackReminderTests: XCTestCase {
    func testNextFireIsTodayOrTomorrow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let afternoon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 15))!
        let night = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 20))!
        let minutes = 17 * 60 + 30
        XCTAssertEqual(ComebackReminder.nextFire(after: afternoon, minutes: minutes, calendar: calendar),
                       calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 17, minute: 30)))
        XCTAssertEqual(ComebackReminder.nextFire(after: night, minutes: minutes, calendar: calendar),
                       calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 17, minute: 30)))
    }

    /// 날짜는 그 시간대의 자정에 넘어간다 — 하루 안에서는 몇 시든 같은 요리, 자정이 지나면 다음 요리.
    func testPickTurnsOverAtLocalMidnight() {
        for zone in ["Asia/Seoul", "America/Los_Angeles", "UTC"] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: zone)!
            let midnight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 20))!
            func pick(_ minutes: Double) -> Int? {
                ComebackReminder.pick(on: midnight.addingTimeInterval(minutes * 60), count: 4, calendar: calendar)
            }
            let today = pick(0)
            for minutes in [1, 480, 600, 1020, 1439] as [Double] { XCTAssertEqual(pick(minutes), today, "\(zone) \(minutes)") }
            XCTAssertNotEqual(pick(-1), today, zone)
            XCTAssertNotEqual(pick(24 * 60), today, zone)
        }
    }

    func testNeverTheSameRecipeTwoDaysRunning() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 17))!
        let picks = (0..<6).compactMap { n in
            ComebackReminder.pick(on: calendar.date(byAdding: .day, value: n, to: start)!, count: 4, calendar: calendar)
        }
        XCTAssertEqual(picks.count, 6)
        for (a, b) in zip(picks, picks.dropFirst()) { XCTAssertNotEqual(a, b) }
        XCTAssertNil(ComebackReminder.pick(on: start, count: 0))
    }
}

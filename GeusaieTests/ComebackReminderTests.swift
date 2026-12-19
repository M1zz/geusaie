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

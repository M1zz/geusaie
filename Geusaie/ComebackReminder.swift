import SwiftUI
import UserNotifications
import LeeoKit

/// 저녁 준비할 때쯤 오늘 해 볼 요리 하나를 권하는 알림 — 기기 안에서만 예약한다(서버 없음). 무료 기능이라 요금제 게이트가 없다.
/// 날마다 다른 요리라 앞으로 14일을 하루씩 예약한다(64개 한도 안). 권하는 요리는 지금 열 수 있는 것만(무료 요리, Pro 면 팩 요리까지).
/// 앱이 뒤로 갈 때 · 설정이 바뀔 때 다시 채운다. 누르면 그 요리의 조리 화면을 연다 (→ RecipeRouter).
enum ComebackReminder {
    static let onKey = "comeback.on"
    /// 자정부터 센 분.
    static let timeKey = "comeback.minutes"
    static let defaultMinutes = 17 * 60 + 30
    static let days = 14
    static let idPrefix = "comeback.day."
    static let recipeKey = "recipe"

    /// 다음에 울릴 시각.
    static func nextFire(after now: Date, minutes: Int, calendar: Calendar = .current) -> Date? {
        calendar.nextDate(after: now, matching: DateComponents(hour: minutes / 60, minute: minutes % 60),
                          matchingPolicy: .nextTime)
    }

    /// 그날 권할 요리 번호 — 날짜마다 돌아가며, 이틀 연속 같은 요리가 나오지 않게.
    static func pick(on date: Date, count: Int, calendar: Calendar = .current) -> Int? {
        guard count > 0 else { return nil }
        // `ordinality(of: .day, in: .era)` 는 시간대를 따르지 않아 서울에서는 아침 9시까지 어제로 센다 — 자정끼리 날수를 센다.
        let origin = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        let day = calendar.dateComponents([.day], from: origin, to: calendar.startOfDay(for: date)).day ?? 0
        return abs(day) % count
    }

    /// 켜져 있으면 앞으로 14일을 다시 채우고, 꺼져 있으면 지운다.
    @MainActor static func refresh() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (0..<days).map { idPrefix + "\($0)" })
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: onKey) else { return }
        let minutes = defaults.object(forKey: timeKey) as? Int ?? defaultMinutes
        let recipes = RecipeDB.all.filter { Purchases.shared.allows($0) }
        guard var fire = nextFire(after: .now, minutes: minutes) else { return }

        let calendar = Calendar.current
        for n in 0..<days {
            guard let i = pick(on: fire, count: recipes.count, calendar: calendar) else { return }
            let recipe = recipes[i]
            let content = UNMutableNotificationContent()
            content.title = String(localized: "오늘 저녁 뭐 먹지?")
            content.body = String(localized: "\(recipe.emoji) \(recipe.name) 어때요? 냄비 순서는 그사이에가 챙길게요.")
            content.sound = .default
            content.userInfo = [recipeKey: recipe.id]
            let when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            center.add(UNNotificationRequest(identifier: idPrefix + "\(n)", content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
            guard let next = calendar.date(byAdding: .day, value: 1, to: fire) else { return }
            fire = next
        }
    }
}

/// 설정의 스위치 하나 + 시각. 처음 켤 때 권한을 묻고, 막혀 있으면 설정 앱으로 가는 한 줄을 보인다.
struct ComebackReminderRows: View {
    let title: LocalizedStringKey
    @AppStorage(ComebackReminder.onKey) private var on = false
    @AppStorage(ComebackReminder.timeKey) private var minutes = ComebackReminder.defaultMinutes
    @State private var denied = false

    var body: some View {
        Toggle(title, isOn: $on)
            .onChange(of: on) { _, isOn in
                guard isOn else { return ComebackReminder.refresh() }
                Task {
                    let granted = (try? await UNUserNotificationCenter.current()
                        .requestAuthorization(options: [.alert, .sound])) ?? false
                    denied = !granted
                    if !granted { on = false }
                    ComebackReminder.refresh()
                }
            }
            // 켜려다 권한이 막혀 도로 꺼지면 스위치가 살짝 흔들린다.
            .leeoShake(trigger: denied, when: denied)
            .task {
                let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                denied = on && status == .denied
            }
        if on {
            DatePicker("시간", selection: time, displayedComponents: .hourAndMinute)
        }
        if denied {
            Button("알림이 꺼져 있어요. 설정에서 켜 주세요.") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .font(.footnote)
        }
    }

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            minutes = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            ComebackReminder.refresh()
        }
    }
}

import XCTest

/// 알리오 올리오를 처음부터 끝까지 '다음'만 눌러 따라간다(약 15분).
final class QAFullCookTests: XCTestCase {
    func testFullAglioOlio() {
        let app = qaLaunch()
        qaFinishOnboarding(app)
        qaAllowSystemAlerts()
        qaOpenRecipe(app, "알리오 올리오")
        qaStartCooking(app)
        let start = Date()
        var lastTask = ""
        var seenSauce = false, seenPasta = false
        while Date().timeIntervalSince(start) < 25 * 60 {
            let t = qaTexts(app)
            if t.contains(where: { $0.contains("완성") && !$0.hasPrefix("완성 예정") }) || !app.buttons["조리 중단하고 나가기"].exists { break }
            let all = app.staticTexts.allElementsBoundByIndex
            if let i = all.firstIndex(where: { $0.label.hasPrefix("지금 할 일") }), i + 2 < all.count {
                let task = all[i + 2].label
                if task != lastTask { print("QASTEP \(Int(Date().timeIntervalSince(start)))s \(task) | pots: \(t.filter { $0.contains("중") || $0.contains("있음") }.joined(separator: ","))"); lastTask = task; qaShot(app, "단계-\(task)") }
            }
            if t.contains(where: { $0.contains("면 삶는 중") || $0.contains("삶는") }) { seenPasta = true }
            if t.contains(where: { $0.contains("소스") && $0.contains("중") && $0 != "소스팬" }) { seenSauce = true }
            let next = app.buttons["다음"]
            if next.exists && next.isHittable { next.tap() }
            sleep(5)
        }
        print("QAEND-FULL \(Int(Date().timeIntervalSince(start)))s\n" + app.debugDescription)
        qaShot(app, "요리-끝")
        print("QA seenPasta=\(seenPasta) seenSauce=\(seenSauce)")
        XCTAssertFalse(app.buttons["조리 중단하고 나가기"].exists && Date().timeIntervalSince(start) >= 25 * 60, "25분이 지나도 요리가 끝나지 않는다")
        XCTAssertTrue(seenPasta, "면 삶는 단계가 안 나왔다")
    }
}

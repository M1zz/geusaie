import XCTest

/// QA 시험 공용: 언어를 정해 켜고, 온보딩을 넘기고, 시스템 권한 창을 처리한다.
extension XCTestCase {
    @discardableResult
    func qaLaunch(lang: String = "ko", locale: String = "ko_KR", extra: [String] = [], app: XCUIApplication = XCUIApplication()) -> XCUIApplication {
        app.launchArguments = ["-AppleLanguages", "(\(lang))", "-AppleLocale", locale] + extra
        app.launch()
        return app
    }

    /// 온보딩이 떠 있으면 끝까지 넘긴다(언어와 무관하게 마지막 버튼을 누른다).
    func qaFinishOnboarding(_ app: XCUIApplication) {
        for _ in 0..<6 {
            sleep(1)
            let buttons = app.buttons.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.minY > app.frame.height * 0.75 }
            guard let b = buttons.last else { return }
            if app.buttons["gearshape"].firstMatch.isHittable { return }
            b.tap()
        }
    }

    /// 앱 밖 시스템 창(알림 · 마이크 · 음성 인식 권한)을 허용으로 닫는다.
    func qaAllowSystemAlerts() {
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            let alert = sb.alerts.firstMatch
            guard alert.waitForExistence(timeout: 2) else { return }
            // 권한 창만 허용한다. 계정 로그인 같은 다른 창은 건드리지 않는다.
            guard let allow = alert.buttons.allElementsBoundByIndex.first(where: { ["허용", "Allow", "앱을 사용하는 동안 허용", "Allow While Using App"].contains($0.label) }) else { return }
            allow.tap()
        }
    }

    func qaShot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    func qaDump(_ app: XCUIApplication, _ tag: String) {
        sleep(2)
        print("QADUMP-\(tag)\n" + app.debugDescription + "\nQAEND")
        qaShot(app, tag)
    }
}

/// 한국어로 고정한 화면 도우미.
extension XCTestCase {
    func qaTexts(_ app: XCUIApplication) -> [String] {
        app.staticTexts.allElementsBoundByIndex.map { $0.label }
    }

    /// 홈에서 레시피를 열어 미리보기 화면까지 간다.
    func qaOpenRecipe(_ app: XCUIApplication, _ prefix: String) {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(prefix) 줄이 홈에 없다")
        row.tap()
        qaCloseTips(app)
    }

    /// 화면 위에 뜨는 작은 안내 풍선을 닫는다.
    func qaCloseTips(_ app: XCUIApplication) {
        sleep(1)
        let tip = app.buttons["xmark.circle.fill"]
        if tip.exists && tip.isHittable { tip.tap() }
    }

    /// 미리보기에서 요리를 시작한다.
    func qaStartCooking(_ app: XCUIApplication) {
        let start = app.buttons["요리 시작"]
        XCTAssertTrue(start.waitForExistence(timeout: 5), "요리 시작 버튼이 없다")
        start.tap()
        qaAllowSystemAlerts()
        qaCloseTips(app)
    }

    func qaLabelValue(_ app: XCUIApplication, prefix: String) -> String? {
        let e = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        guard e.exists else { return nil }
        return e.label.replacingOccurrences(of: prefix, with: "")
    }

    func qaSeconds(_ mmss: String) -> Int? {
        let p = mmss.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2 else { return nil }
        return p[0] * 60 + p[1]
    }
}

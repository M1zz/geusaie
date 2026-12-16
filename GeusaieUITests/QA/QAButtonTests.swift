import XCTest

/// 버튼: 설정 · 페이월 · 미리보기의 누를 수 있는 것을 하나씩 눌러 반응 · 돌아갈 길을 본다(한국어 고정).
/// 결제 확정 · 바깥 링크(리뷰 · 개인정보 · 지원 페이지 · 이용약관 · 코드 사용)는 누르지 않는다.
final class QAButtonTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = qaLaunch()
        qaFinishOnboarding(app)
        qaAllowSystemAlerts()
    }
    override func tearDown() { app?.terminate() }

    private func snapshot() -> String {
        (app.staticTexts.allElementsBoundByIndex.map { $0.label } + app.buttons.allElementsBoundByIndex.map { $0.label }).joined(separator: "|")
    }

    private func openSettings() {
        app.buttons["gearshape"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["설정"].waitForExistence(timeout: 5))
    }

    private func find(_ prefix: String) -> XCUIElement {
        let e = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        var tries = 0
        while (!e.exists || !e.isHittable) && tries < 4 { app.swipeUp(); tries += 1; sleep(1) }
        return e
    }

    /// 눌러서 무엇이 바뀌는지 보고, 돌아갈 길을 찾는다.
    private func tapAndReturn(_ prefix: String, file: StaticString = #filePath, line: UInt = #line) {
        openSettings()
        let e = find(prefix)
        XCTAssertTrue(e.exists && e.isHittable, "설정에 \(prefix) 가 없다", file: file, line: line)
        let before = snapshot()
        e.tap()
        sleep(3)
        qaAllowSystemAlerts()
        XCTAssertEqual(app.state, .runningForeground, "\(prefix) 를 누르니 앱이 꺼지거나 밖으로 나갔다", file: file, line: line)
        let after = snapshot()
        qaShot(app, "버튼-\(prefix)")
        print("QABTN \(prefix) → " + after.prefix(600))
        XCTAssertNotEqual(before, after, "\(prefix) 를 눌러도 아무 반응이 없다", file: file, line: line)
        // 돌아가기: 한 번씩 눌러 보고, 누른 줄이 다시 보이면(설정 목록으로 돌아옴) 성공.
        let backs = [app.buttons["BackButton"].firstMatch] + ["닫기", "완료", "취소", "나중에", "Cancel", "Done", "Close"].map { app.buttons[$0].firstMatch }
        var back = e.exists && e.isHittable
        for _ in 0..<3 where !back {
            if let b = backs.first(where: { $0.exists && $0.isHittable }) { print("QABACK \(prefix) ← \(b.label)"); b.tap() } else { app.swipeDown(velocity: .fast) }
            sleep(2)
            back = e.exists && e.isHittable
        }
        XCTAssertTrue(back, "\(prefix) 화면에서 설정으로 돌아갈 길이 없다", file: file, line: line)
    }

    func test01_ProRow() { tapAndReturn("그사이에 Pro") }
    /// 구매 복원: 기기 계정 로그인 창이 뜨면 취소하고 사람 몫으로 남긴다.
    func test02_Restore() {
        openSettings()
        let e = find("구매 복원")
        e.tap()
        sleep(4)
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let sys = sb.alerts.firstMatch.exists
        qaShot(app, "버튼-구매복원")
        print("QAOBS restore systemAlert=\(sys) texts=\(sys ? sb.alerts.firstMatch.staticTexts.allElementsBoundByIndex.map { $0.label } : [])")
        if sys { (sb.alerts.firstMatch.buttons["Cancel"].exists ? sb.alerts.firstMatch.buttons["Cancel"] : sb.alerts.firstMatch.buttons["취소"]).tap(); sleep(3) }
        if sb.alerts.firstMatch.exists, sb.alerts.firstMatch.buttons["Cancel"].exists { sb.alerts.firstMatch.buttons["Cancel"].tap(); sleep(3) }
        sleep(3)
        let texts = qaTexts(app) + app.alerts.firstMatch.staticTexts.allElementsBoundByIndex.map { $0.label }
        print("QAOBS restore after-cancel inAppAlert=\(app.alerts.firstMatch.exists) texts=\(texts.suffix(8))")
        qaShot(app, "버튼-구매복원-뒤")
        XCTAssertEqual(app.state, .runningForeground)
    }
    func test03_Feedback() { tapAndReturn("피드백 보내기") }
    func test04_Shortcuts() { tapAndReturn("Siri와 단축어") }
    func test05_Backup() { tapAndReturn("백업 및 복원") }
    func test06_Roadmap() { tapAndReturn("앞으로 만들 기능") }
    /// 친구에게 소개하기: 공유 시트가 뜨고 닫힌다(보내지는 않는다).
    func test07_Share() {
        openSettings()
        let e = find("친구에게 소개하기")
        e.tap()
        sleep(4)
        print("QADUMP-share\n" + app.debugDescription.prefix(3000))
        qaShot(app, "버튼-공유")
        let sheet = app.otherElements["ActivityListView"].exists || app.navigationBars["UIActivityContentView"].exists || app.collectionViews.count > 0
        XCTAssertTrue(sheet, "친구에게 소개하기를 눌러도 공유 창이 안 뜬다")
        let close = app.buttons.matching(NSPredicate(format: "label IN {'닫기','Close'} OR identifier == 'Close'")).firstMatch
        if close.exists && close.isHittable { close.tap() } else { app.swipeDown(velocity: .fast) }
        sleep(2)
        XCTAssertTrue(e.exists && e.isHittable, "공유 창을 닫아도 설정으로 안 돌아온다")
    }
    func test08_Support() { tapAndReturn("개발자 응원하기") }
    func test09_Gift() { tapAndReturn("Pro 선물하기") }

    func test10_ReplayOnboarding() {
        openSettings()
        let e = find("사용 방법 다시 보기")
        e.tap()
        XCTAssertTrue(app.buttons["다음"].waitForExistence(timeout: 5) || app.buttons["시작하기"].exists, "사용 방법이 다시 안 나온다")
        var n = 0
        while app.buttons["다음"].exists && n < 5 { app.buttons["다음"].tap(); sleep(1); n += 1 }
        XCTAssertTrue(app.buttons["시작하기"].waitForExistence(timeout: 3), "마지막 장에 시작하기가 없다")
        app.buttons["시작하기"].tap()
        sleep(3)
        qaShot(app, "버튼-사용방법-끝")
        print("QAOBS replay-end texts=\(qaTexts(app).prefix(10)) buttons=\(app.buttons.allElementsBoundByIndex.map { $0.label }.prefix(10))")
        XCTAssertFalse(app.buttons["시작하기"].exists && app.buttons["시작하기"].isHittable, "온보딩 끝에서 시작하기를 눌러도 닫히지 않는다")
    }

    func test11_SettingsClose() {
        openSettings()
        app.buttons["닫기"].firstMatch.tap()
        sleep(2)
        XCTAssertTrue(app.buttons["gearshape"].firstMatch.isHittable, "설정 닫기를 눌러도 홈으로 안 돌아온다")
    }

    func test12_PreviewClose() {
        qaOpenRecipe(app, "알리오 올리오")
        app.buttons["chevron.down"].firstMatch.tap()
        sleep(2)
        XCTAssertTrue(app.buttons["gearshape"].firstMatch.isHittable, "미리보기 닫기를 눌러도 홈으로 안 돌아온다")
    }

    func test13_ExitCancelKeepsCooking() {
        qaOpenRecipe(app, "알리오 올리오")
        qaStartCooking(app)
        app.buttons["다음"].tap()
        app.buttons["조리 중단하고 나가기"].tap()
        XCTAssertTrue(app.buttons["중단하고 나가기"].waitForExistence(timeout: 3))
        let cancel = app.buttons["취소"].firstMatch
        if cancel.exists { cancel.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap() }
        sleep(2)
        XCTAssertTrue(app.staticTexts["재료 꺼내고 팬 올리기"].exists, "취소했는데 진행이 사라졌다")
        XCTAssertTrue(app.buttons["조리 중단하고 나가기"].isHittable)
    }

    func test14_PaywallMorePlans() {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '김치찌개와 계란말이'")).firstMatch.tap()
        let more = app.buttons["주 · 월 구독도 보기"]
        XCTAssertTrue(more.waitForExistence(timeout: 8))
        let before = snapshot()
        more.tap(); sleep(2)
        print("QABTN 주월 → " + snapshot().prefix(800))
        XCTAssertNotEqual(before, snapshot(), "주 · 월 구독도 보기를 눌러도 반응이 없다")
        qaShot(app, "버튼-주월구독")
    }

    /// 손이 빈 '냄비 기다리기' 동안에도 '다음' 버튼은 눌린다 — 누르면 무언가 반응해야 한다(넘어가거나, 지금은 못 넘어간다고 알리거나).
    func test15_NextWhileWaitingResponds() {
        qaOpenRecipe(app, "알리오 올리오")
        qaStartCooking(app)
        for _ in 0..<5 { app.buttons["다음"].tap(); sleep(1) }
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '손은 다 했어요'")).firstMatch.waitForExistence(timeout: 5))
        let before = snapshot().replacingOccurrences(of: "\\d+:\\d\\d", with: "", options: .regularExpression)
        app.buttons["다음"].tap(); sleep(2)
        let after = snapshot().replacingOccurrences(of: "\\d+:\\d\\d", with: "", options: .regularExpression)
        print("QAOBS next-while-waiting changed=\(before != after) texts=\(qaTexts(app).prefix(16))")
        qaShot(app, "기다리는중-다음")
        XCTAssertNotEqual(before, after, "냄비를 기다리는 동안 '다음'을 눌러도 아무 반응이 없다")
    }
}

import XCTest

/// 저장: 강제로 끄고 다시 켠 뒤에도 남아야 하는 것.
final class QAPersistenceTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = qaLaunch()
        qaFinishOnboarding(app)
        qaAllowSystemAlerts()
    }

    override func tearDown() { app?.terminate() }

    private func relaunch() {
        app.terminate()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        app = qaLaunch(app: app)
        qaAllowSystemAlerts()
    }

    /// 온보딩을 마치면 다시 켜도 또 나오지 않는다.
    func test01_OnboardingNotShownAgain() {
        relaunch()
        sleep(3)
        XCTAssertTrue(app.buttons["gearshape"].firstMatch.isHittable, "다시 켰는데 온보딩이 또 떠서 홈을 가린다")
        XCTAssertFalse(app.buttons["건너뛰기"].exists)
    }

    /// 글자 크기를 바꾸면 다시 켠 뒤에도 그 크기다.
    func test02_FontSizeSurvivesRelaunch() {
        qaOpenRecipe(app, "알리오 올리오")
        let size = app.buttons["글자 크기"].firstMatch
        XCTAssertTrue(size.waitForExistence(timeout: 5))
        size.tap()
        app.buttons["더 크게"].tap()
        sleep(1)
        XCTAssertEqual(size.value as? String, "더 크게")
        relaunch()
        qaOpenRecipe(app, "알리오 올리오")
        let after = app.buttons["글자 크기"].firstMatch
        XCTAssertTrue(after.waitForExistence(timeout: 5))
        XCTAssertEqual(after.value as? String, "더 크게", "다시 켰더니 글자 크기가 돌아갔다")
        after.tap(); app.buttons["크게"].tap() // 원래대로
    }

    /// 마이크를 끈 선택이 다음 요리에도 남는가(약속은 없음 — 관찰만).
    func test03_ObserveMicChoiceNextCook() {
        qaOpenRecipe(app, "알리오 올리오")
        qaStartCooking(app)
        app.buttons["마이크 끄기"].tap()
        sleep(1)
        relaunch()
        qaOpenRecipe(app, "알리오 올리오")
        qaStartCooking(app)
        let on = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '마이크 켜짐'")).firstMatch.waitForExistence(timeout: 4)
        print("QAOBS mic-after-relaunch on=\(on)")
    }

    /// 요리 중 앱이 강제로 꺼지면 어떻게 되는가(약속은 없음 — 관찰만).
    func test04_ObserveCookAfterKill() {
        qaOpenRecipe(app, "알리오 올리오")
        qaStartCooking(app)
        app.buttons["다음"].tap(); app.buttons["다음"].tap()
        sleep(2)
        relaunch()
        sleep(3)
        let cooking = app.buttons["조리 중단하고 나가기"].exists
        print("QAOBS cook-restored=\(cooking) texts=\(qaTexts(app).prefix(12))")
        qaShot(app, "강제종료-뒤")
    }
}

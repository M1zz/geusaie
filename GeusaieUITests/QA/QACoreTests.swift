import XCTest

/// 핵심 기능: 스토어 설명이 약속한 일을 첫 화면부터 따라간다(한국어 고정).
final class QACoreTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = qaLaunch()
        qaFinishOnboarding(app)
        qaAllowSystemAlerts()
    }

    override func tearDown() {
        if let app, app.state == .runningForeground { qaShot(app, "끝-\(name)") }
        app?.terminate()
    }

    /// 홈에 무료 파스타 두 개와 잠긴 팩이 보인다.
    func test01_HomeListsRecipes() {
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '알리오 올리오'")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '토마토 크림 파스타'")).firstMatch.exists)
    }

    /// 레시피를 열면 시작 전 계획(첫 할 일 · 냄비 두 개 · 타임라인)이 보인다.
    func test02_PreviewShowsPlan() {
        qaOpenRecipe(app, "알리오 올리오")
        let t = qaTexts(app)
        XCTAssertTrue(t.contains("시작하면 이것부터"))
        XCTAssertTrue(t.contains("면냄비") && t.contains("소스팬"), "냄비 두 개가 안 보인다")
        XCTAssertTrue(t.contains { $0.hasPrefix("타임라인") }, "타임라인이 없다")
        XCTAssertNotNil(qaLabelValue(app, prefix: "완성 예정 시각, "), "완성 예정 시각이 없다")
    }

    /// 지금 할 일 하나 → 다음을 누르면 다음 할 일로 넘어간다.
    func test03_NextMovesToNextTask() {
        qaOpenRecipe(app, "알리오 올리오")
        qaStartCooking(app)
        XCTAssertTrue(app.staticTexts["물 올리고 센 불 켜기"].waitForExistence(timeout: 5))
        XCTAssertTrue(qaTexts(app).contains { $0.hasPrefix("지금 할 일") })
        app.buttons["다음"].tap()
        XCTAssertTrue(app.staticTexts["재료 꺼내고 팬 올리기"].waitForExistence(timeout: 5), "다음 할 일로 안 넘어갔다")
        XCTAssertFalse(app.staticTexts["물 올리고 센 불 켜기"].exists, "앞 할 일이 그대로 남아 있다")
    }

    /// 냄비마다 남은 시간을 따로 센다: 물을 올린 면냄비 시간이 줄어든다.
    func test04_PotCountsDown() {
        qaOpenRecipe(app, "알리오 올리오")
        qaStartCooking(app)
        app.buttons["다음"].tap()
        let status = app.staticTexts["물 끓이는 중"]
        XCTAssertTrue(status.waitForExistence(timeout: 5), "면냄비가 물 끓이는 중으로 바뀌지 않았다")
        func potTime() -> Int? {
            let all = app.staticTexts.allElementsBoundByIndex
            guard let i = all.firstIndex(where: { $0.label == "물 끓이는 중" }), i + 1 < all.count else { return nil }
            return qaSeconds(all[i + 1].label)
        }
        guard let a = potTime() else { return XCTFail("면냄비 남은 시간이 안 보인다") }
        sleep(6)
        guard let b = potTime() else { return XCTFail("면냄비 남은 시간이 사라졌다") }
        XCTAssertLessThan(b, a, "면냄비 남은 시간이 줄지 않는다 (\(a) → \(b))")
        XCTAssertTrue(app.staticTexts["비어 있음"].exists, "소스팬은 따로 비어 있어야 한다")
    }

    /// 일시정지하면 진행 시간이 멈추고, 다시 누르면 흐른다.
    func test05_PauseStopsClock() {
        qaOpenRecipe(app, "알리오 올리오")
        qaStartCooking(app)
        sleep(2)
        app.buttons["일시정지"].tap()
        sleep(1)
        let a = qaLabelValue(app, prefix: "진행 시간, ")
        sleep(5)
        let b = qaLabelValue(app, prefix: "진행 시간, ")
        XCTAssertEqual(a, b, "일시정지 중인데 진행 시간이 흐른다")
        let resume = app.buttons.allElementsBoundByIndex.first { $0.frame.minY > app.frame.height * 0.85 && $0.label != "다음" && $0.label != "마이크 끄기" && $0.label != "마이크 켜기" && $0.isHittable }
        guard let resume else { return XCTFail("다시 시작 버튼을 못 찾았다") }
        print("QA resume label: \(resume.label)")
        resume.tap()
        sleep(4)
        let c = qaLabelValue(app, prefix: "진행 시간, ")
        XCTAssertNotEqual(b, c, "다시 시작했는데 진행 시간이 멈춰 있다")
    }

    /// 늦어지면 뒤가 함께 밀린다: 첫 일을 오래 붙잡으면 완성 예정 시각이 늦어진다.
    func test06_LateShiftsFinishTime() {
        qaOpenRecipe(app, "알리오 올리오")
        qaStartCooking(app)
        guard let a = qaLabelValue(app, prefix: "완성 예정 시각, ") else { return XCTFail("완성 예정 시각 없음") }
        sleep(130) // '보통 15초' 일을 2분 넘게 붙잡는다
        guard let b = qaLabelValue(app, prefix: "완성 예정 시각, ") else { return XCTFail("완성 예정 시각 사라짐") }
        print("QA finish \(a) → \(b)")
        XCTAssertNotEqual(a, b, "첫 일을 2분 늦췄는데 완성 예정 시각이 그대로다")
    }

    /// 마이크가 켜져 있는 동안은 화면에 보이고, 조리 화면을 벗어나면 꺼진다.
    func test07_MicShownOnlyWhileCooking() {
        qaOpenRecipe(app, "알리오 올리오")
        qaStartCooking(app)
        let banner = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '마이크 켜짐'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 5), "조리 중 마이크 표시가 없다")
        app.buttons["조리 중단하고 나가기"].tap()
        let confirm = app.buttons["중단하고 나가기"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3), "나가기 확인이 안 뜬다")
        confirm.tap()
        XCTAssertTrue(app.buttons["gearshape"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertTrue(app.buttons["gearshape"].firstMatch.isHittable, "나간 뒤 홈으로 돌아오지 않았다")
        XCTAssertFalse(banner.exists, "조리 화면을 나갔는데 마이크 표시가 남아 있다")
        // 다시 들어가면 처음부터(진행이 사라진다고 안내했다)
        qaOpenRecipe(app, "알리오 올리오")
        XCTAssertTrue(app.buttons["요리 시작"].waitForExistence(timeout: 5), "나간 뒤 다시 열면 시작 전 화면이어야 한다")
        XCTAssertFalse(banner.exists, "시작 전 화면에서 마이크가 켜져 있다")
    }

    /// 마이크 끄기를 누르면 표시가 사라진다.
    func test08_MicCanBeTurnedOff() {
        qaOpenRecipe(app, "알리오 올리오")
        qaStartCooking(app)
        let banner = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '마이크 켜짐'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 5))
        app.buttons["마이크 끄기"].tap()
        sleep(1)
        XCTAssertFalse(banner.exists, "마이크를 껐는데 켜짐 표시가 남아 있다")
    }

    /// 글자 크기를 네 단계로 바꿀 수 있고, 바꾸면 지금 할 일 글자가 커진다.
    func test09_FontSizeFourSteps() {
        qaOpenRecipe(app, "알리오 올리오")
        qaStartCooking(app)
        let title = app.staticTexts["물 올리고 센 불 켜기"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        app.buttons["글자 크기"].firstMatch.tap()
        for l in ["보통", "크게", "더 크게", "아주 크게"] { XCTAssertTrue(app.buttons[l].waitForExistence(timeout: 3), "\(l) 단계가 없다") }
        app.buttons["보통"].tap()
        sleep(1)
        let small = title.frame.height
        app.buttons["글자 크기"].firstMatch.tap()
        app.buttons["아주 크게"].tap()
        sleep(1)
        let big = title.frame.height
        XCTAssertGreaterThan(big, small, "아주 크게로 바꿨는데 글자가 커지지 않았다")
        XCTAssertEqual(app.buttons["글자 크기"].firstMatch.value as? String, "아주 크게")
        // 되돌려 둔다(다른 시험에 남기지 않게)
        app.buttons["글자 크기"].firstMatch.tap(); app.buttons["크게"].tap()
    }

    /// 잠긴 팩을 누르면 Pro 안내가 뜨고, 나중에로 닫으면 홈으로 돌아온다.
    func test10_LockedPackShowsPaywall() {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '김치찌개와 계란말이'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["레시피 팩은 Pro에서 열려요"].waitForExistence(timeout: 8), "잠긴 팩을 눌렀는데 Pro 안내가 없다")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '연 구독'")).firstMatch.exists, "구매 선택지가 없다")
        app.buttons["나중에"].tap()
        sleep(2)
        XCTAssertTrue(app.buttons["gearshape"].firstMatch.isHittable, "나중에를 눌러도 홈으로 안 돌아온다")
        XCTAssertFalse(app.buttons["요리 시작"].exists, "무료 사용자가 잠긴 레시피로 들어갔다")
    }

    /// 두 번째 무료 레시피도 시작된다.
    func test11_TomatoCreamStarts() {
        qaOpenRecipe(app, "토마토 크림 파스타")
        qaStartCooking(app)
        XCTAssertTrue(app.buttons["다음"].waitForExistence(timeout: 5))
        XCTAssertTrue(qaTexts(app).contains { $0.hasPrefix("지금 할 일") }, "지금 할 일이 안 보인다")
        let first = qaTexts(app)
        app.buttons["다음"].tap(); sleep(1)
        XCTAssertNotEqual(first.filter { !$0.contains(":") }, qaTexts(app).filter { !$0.contains(":") }, "다음을 눌러도 화면이 그대로다")
    }
}

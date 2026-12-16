import XCTest

/// 다국어: 언어마다 주요 화면을 돌며 글자를 모은다. 문구가 아니라 자리 · 식별자로 찾는다.
final class QALocaleTests: XCTestCase {
    var app: XCUIApplication!
    var seen: [String: [String]] = [:]
    var lang = ""

    override func setUp() { continueAfterFailure = true }
    override func tearDown() { app?.terminate() }

    private func collect(_ screen: String) {
        sleep(2)
        let labels = (app.staticTexts.allElementsBoundByIndex + app.buttons.allElementsBoundByIndex).map { $0.label }.filter { !$0.isEmpty }
        seen[screen] = labels
        qaShot(app, "\(lang)-\(screen)")
        print("QALOC \(lang) \(screen): " + labels.joined(separator: " ¦ "))
    }

    private func bottomButtons() -> [XCUIElement] {
        app.buttons.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.minY > app.frame.height * 0.85 }
    }

    private func recipeRows() -> [XCUIElement] {
        app.buttons.allElementsBoundByIndex.filter { $0.frame.width > 300 && $0.frame.height > 70 && $0.frame.height < 140 }
    }

    private func closeTip() { qaCloseTips(app) }

    private func walk(lang: String, locale: String) {
        self.lang = lang
        app = qaLaunch(lang: lang, locale: locale)
        qaFinishOnboarding(app)
        qaAllowSystemAlerts()
        XCTAssertTrue(app.buttons["gearshape"].firstMatch.waitForExistence(timeout: 10), "[\(lang)] 홈이 안 뜬다")
        collect("홈")
        // 설정
        app.buttons["gearshape"].firstMatch.tap()
        collect("설정")
        app.swipeUp(); collect("설정-아래")
        // 사용 방법 다시 보기 = 설정 맨 아래 줄
        if let last = app.buttons.allElementsBoundByIndex.filter({ $0.isHittable && $0.frame.width > 300 }).last {
            last.tap(); collect("온보딩1")
            for i in 2...3 {
                if let b = bottomButtons().last { b.tap(); collect("온보딩\(i)") }
            }
            if let b = bottomButtons().last { b.tap() }
            sleep(1)
        }
        // 설정 닫기
        app.terminate(); app = qaLaunch(lang: lang, locale: locale); qaAllowSystemAlerts()
        // 잠긴 팩 → 페이월
        let rows = recipeRows()
        XCTAssertGreaterThanOrEqual(rows.count, 4, "[\(lang)] 레시피 줄이 4개가 아니다")
        if rows.count >= 3 {
            rows[2].tap(); collect("페이월"); app.swipeUp(); collect("페이월-아래")
            app.terminate(); app = qaLaunch(lang: lang, locale: locale); qaAllowSystemAlerts()
        }
        // 미리보기 → 조리
        recipeRows().first?.tap()
        closeTip()
        collect("미리보기")
        if let start = bottomButtons().last { start.tap() }
        qaAllowSystemAlerts(); closeTip()
        collect("조리")
        if let next = bottomButtons().last { next.tap() }
        collect("조리2")
        app.buttons.allElementsBoundByIndex.first { $0.frame.minY < 120 && $0.frame.minX > 300 && $0.isHittable }?.tap()
        collect("글자크기")
        app.tap(); sleep(1)
        app.buttons["chevron.down"].firstMatch.tap()
        collect("나가기확인")
        // 토마토도 한 번
        app.terminate(); app = qaLaunch(lang: lang, locale: locale); qaAllowSystemAlerts()
        if recipeRows().count > 1 { recipeRows()[1].tap(); closeTip(); collect("미리보기-토마토") }
    }

    private func check(expectHangul: Bool) {
        let keyLike = try! NSRegularExpression(pattern: "^[a-z][A-Za-z0-9]*([._][A-Za-z0-9]+)+$")
        for (screen, labels) in seen.sorted(by: { $0.key < $1.key }) {
            for l in labels {
                let r = NSRange(l.startIndex..., in: l)
                if keyLike.firstMatch(in: l, range: r) != nil, !["gearshape"].contains(l) {
                    XCTFail("[\(lang)] \(screen): 번역 키가 그대로 보인다 — \(l)")
                }
                if !expectHangul, l.range(of: "\\p{Script=Hangul}", options: .regularExpression) != nil {
                    XCTFail("[\(lang)] \(screen): 한글이 섞였다 — \(l)")
                }
            }
        }
    }

    func testKorean() { walk(lang: "ko", locale: "ko_KR"); check(expectHangul: true) }
    func testEnglishUS() { walk(lang: "en-US", locale: "en_US"); check(expectHangul: false) }
}

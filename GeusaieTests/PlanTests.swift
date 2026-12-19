import XCTest
import CoreSpotlight
@testable import Geusaie

// 시간표(Plan)는 이 앱의 심장이다. 화면은 이 계산을 그대로 그리기만 하므로,
// 여기서 틀리면 사용자는 면이 퍼진 뒤에야 안다.

final class RecipeDataTests: XCTestCase {

    /// 냄비가 혼자 도는 시간 앞에는 반드시 '불 켜기' 같은 사람의 시작 동작이 있어야 한다
    func testEveryCookHasAStarterAction() {
        for recipe in RecipeDB.all {
            XCTAssertTrue(recipe.unstartedCooks.isEmpty,
                          "\(recipe.id): 시작 동작 없는 냄비 일 \(recipe.unstartedCooks.map(\.id))")
        }
    }

    /// 트리거가 가리키는 일이 실제로 레시피 안에 있어야 한다 (없으면 그 사슬이 영영 안 잡힌다)
    func testTriggersReferToExistingSteps() {
        for recipe in RecipeDB.all {
            let ids = Set(recipe.steps.map(\.id))
            XCTAssertEqual(ids.count, recipe.steps.count, "\(recipe.id): 같은 id 가 둘 이상")
            for step in recipe.steps {
                switch step.trigger {
                case .atStart: break
                case .after(let ref), .endingWith(let ref):
                    XCTAssertTrue(ids.contains(ref), "\(recipe.id)/\(step.id) → 없는 일 \(ref)")
                }
            }
        }
    }

    func testChainsMatchPotLanes() {
        for recipe in RecipeDB.all {
            XCTAssertEqual(recipe.chains.count, recipe.potLanes.count, recipe.id)
            for (lane, chain) in zip(recipe.potLanes, recipe.chains) {
                XCTAssertTrue(chain.allSatisfy { $0.lane == lane }, "\(recipe.id): \(lane) 사슬에 다른 냄비 일")
            }
            XCTAssertTrue(recipe.preps.allSatisfy(\.isPrep), "\(recipe.id): 도마 일 목록에 냄비 일")
        }
    }

    /// 단축어가 고르는 요리는 레시피 DB 에 실제로 있어야 한다
    func testShortcutChoicesExistInRecipeDB() {
        let ids = Set(RecipeDB.all.map(\.id))
        for choice in RecipeChoice.allCases {
            XCTAssertTrue(ids.contains(choice.rawValue), "단축어 요리 \(choice.rawValue) 가 DB 에 없다")
        }
    }
}

/// 아이폰 검색 — 모든 요리가 이름으로 올라가고, 누르면 그 요리로 돌아온다
final class RecipeSpotlightTests: XCTestCase {
    func testEveryRecipeIsSearchableByName() {
        let items = RecipeSpotlight.items
        XCTAssertEqual(items.map(\.uniqueIdentifier), RecipeDB.all.map(\.id))
        XCTAssertEqual(items.map(\.attributeSet.title), RecipeDB.all.map(\.name))

        let tapped = NSUserActivity(activityType: CSSearchableItemActionType)
        tapped.userInfo = [CSSearchableItemActivityIdentifier: "tomato-cream"]
        XCTAssertEqual(RecipeSpotlight.recipeID(from: tapped), "tomato-cream")
    }
}

final class PlanTests: XCTestCase {

    /// 아무것도 안 한 상태의 계획 — 모든 일이 잡히고, 사슬은 순서대로 이어진다
    func testPreviewPlanSchedulesEveryStepInOrder() {
        for recipe in RecipeDB.all {
            let plan = recipe.previewPlan
            for step in recipe.steps {
                XCTAssertGreaterThanOrEqual(plan.end(step) - plan.start(step), step.duration,
                                            "\(recipe.id)/\(step.id) 길이가 줄었다")
                XCTAssertLessThanOrEqual(plan.end(step), plan.total, "\(recipe.id)/\(step.id) 가 끝 시각을 넘는다")
            }
            for chain in recipe.chains {
                for (a, b) in zip(chain, chain.dropFirst()) {
                    XCTAssertGreaterThanOrEqual(plan.start(b), plan.end(a),
                                                "\(recipe.id): \(b.id) 가 \(a.id) 끝나기 전에 시작")
                }
            }
        }
    }

    /// 도마 일은 손이 냄비에 가 있는 동안(action)에는 진행되지 않는다
    func testPrepNeverStartsInsideAnAction() {
        for recipe in RecipeDB.all {
            let plan = recipe.previewPlan
            let actions = recipe.steps.filter { $0.role == .action }.map { (plan.start($0), plan.end($0)) }
            for prep in recipe.preps {
                let s = plan.start(prep)
                for (a, b) in actions where a < b {
                    XCTAssertFalse(a <= s && s < b, "\(recipe.id)/\(prep.id) 가 냄비 일 도중에 시작")
                }
            }
        }
    }

    /// '그 일이 끝나면 이어서' — after 트리거는 참조한 일이 끝난 뒤에 시작한다
    func testAfterTriggerWaitsForReference() {
        for recipe in RecipeDB.all {
            let plan = recipe.previewPlan
            for step in recipe.steps {
                if case .after(let ref) = step.trigger, let r = recipe.step(ref) {
                    XCTAssertGreaterThanOrEqual(plan.start(step), plan.end(r), "\(recipe.id)/\(step.id)")
                }
            }
        }
    }

    /// 첫 냄비 동작을 늦게 하면 그 냄비의 뒤따르는 일도 같이 밀린다 — 실제 부엌처럼
    func testLateStartPushesTheChain() {
        let recipe = RecipeDB.aglioOlio
        guard let chain = recipe.chains.first, let first = chain.first, chain.count > 1 else {
            return XCTFail("면냄비 사슬이 없다")
        }
        let base = recipe.previewPlan
        let delay = 180

        var state = CookState()
        state.now = base.start(first) + delay
        state.startedAt[first.id] = base.start(first) + delay
        state.doneAt[first.id] = base.start(first) + delay + first.duration
        let late = Plan(recipe, state)

        let next = chain[1]
        XCTAssertEqual(late.start(next) - base.start(next), delay, "다음 일이 늦은 만큼 밀리지 않았다")
        XCTAssertGreaterThanOrEqual(late.total, base.total + delay)
    }

    /// 손이 노는 시간은 0 이상, 전체 시간 이하
    func testHandsIdleIsWithinTotal() {
        for recipe in RecipeDB.all {
            XCTAssertGreaterThanOrEqual(recipe.handsIdleSeconds, 0)
            XCTAssertLessThanOrEqual(recipe.handsIdleSeconds, recipe.estimatedSeconds)
        }
    }
}

final class HelperTests: XCTestCase {

    func testFormatSeconds() {
        XCTAssertEqual(formatSeconds(0), "0:00")
        XCTAssertEqual(formatSeconds(65), "1:05")
        XCTAssertEqual(formatSeconds(3600), "1:00:00")
        XCTAssertEqual(formatSeconds(3725), "1:02:05")
        XCTAssertEqual(formatSeconds(-5), "0:00")
    }

    func testPaceEasedIsMonotonicAndClamped() {
        XCTAssertEqual(Pace.eased(-1), 0)
        XCTAssertEqual(Pace.eased(0), 0)
        XCTAssertEqual(Pace.eased(1), 1)
        XCTAssertEqual(Pace.eased(2), 1)
        var last = -1.0
        for i in 0...20 {
            let v = Pace.eased(Double(i) / 20)
            XCTAssertGreaterThanOrEqual(v, last)
            last = v
        }
        // 처음엔 쭉 차오른다 — 절반 시점에 절반보다 많이
        XCTAssertGreaterThan(Pace.eased(0.5), 0.5)
    }

    @MainActor
    func testHearsNextOnlyAtTheEnd() {
        XCTAssertTrue(VoiceCue.hearsNext("다음"))
        XCTAssertTrue(VoiceCue.hearsNext("자 이제 다음"))
        XCTAssertTrue(VoiceCue.hearsNext("다음 단계"))
        // 앞에서 한 번 나온 '다음'이 계속 걸리면 안 된다
        XCTAssertFalse(VoiceCue.hearsNext("다음 거 하기 전에 물 좀 더 넣고"))
        XCTAssertFalse(VoiceCue.hearsNext(""))
    }

    @MainActor
    func testHearsNextInTheAppLanguage() {
        XCTAssertTrue(VoiceCue.hearsNext("OK next", language: "en"))
        XCTAssertTrue(VoiceCue.hearsNext("Next", language: "en-GB"))
        XCTAssertTrue(VoiceCue.hearsNext("und weiter", language: "de"))
        XCTAssertTrue(VoiceCue.hearsNext("Proximo", language: "pt-BR"))
        XCTAssertTrue(VoiceCue.hearsNext("次へ", language: "ja"))
        XCTAssertTrue(VoiceCue.hearsNext("طيب التالي", language: "ar"))
        XCTAssertTrue(VoiceCue.hearsNext("التالي", language: "ar"))
        XCTAssertTrue(VoiceCue.hearsNext("下一步", language: "zh-Hans"))
        XCTAssertTrue(VoiceCue.hearsNext("ต่อไป", language: "th"))
        XCTAssertTrue(VoiceCue.hearsNext("tiếp theo", language: "vi"))
        XCTAssertFalse(VoiceCue.hearsNext("next I add the water and then wait", language: "en"))
        XCTAssertFalse(VoiceCue.hearsNext("다음", language: "en"))
        XCTAssertEqual(VoiceCue.speechLocale(for: "zh-Hant"), "zh-TW")
        XCTAssertEqual(VoiceCue.speechLocale(for: "en-GB"), "en-GB")
    }
}

// 냄비만 기다리는 동안의 "다음"
final class WaitingForPotTests: XCTestCase {

    /// 손이 비었을 때 "다음"은 죽은 버튼이 아니다 — 먼저 묻고, 다 됐다고 하면 다음 냄비 일로 넘어간다
    @MainActor
    func testNextWhileWaitingAsksThenMovesOn() throws {
        let session = CookSession()
        session.prepare(RecipeDB.aglioOlio)
        session.begin()
        defer { session.reset() }
        for _ in 0..<10 where session.dueAction != nil || session.currentPrep != nil { session.advance() }
        XCTAssertNil(session.askedPot)
        XCTAssertEqual(session.runningCooks.map(\.id), ["ao-boil"])

        session.advance()
        let pot = try XCTUnwrap(session.askedPot, "냄비를 기다릴 때 다음을 눌러도 반응이 없다")
        XCTAssertEqual(session.runningCooks.map(\.id), ["ao-boil"], "묻기만 했는데 시계가 멈췄다")

        session.finishPotEarly(pot)
        XCTAssertEqual(session.dueAction?.id, "ao-drop")
    }

    /// 한 번 쓴 팬이 다음 차례를 기다릴 때 '비어 있음'이라고 하지 않는다
    @MainActor
    func testUsedPanIsNotCalledEmpty() throws {
        let session = CookSession()
        session.start(RecipeDB.aglioOlio, at: 477)
        defer { session.reset() }
        let untouched = CookSession()
        untouched.prepare(RecipeDB.aglioOlio)
        let empty = try XCTUnwrap(untouched.potStates.last?.text)
        XCTAssertEqual(session.dueAction?.id, "ao-garlic")
        session.advance()
        XCTAssertNil(session.dueAction)
        XCTAssertNotEqual(session.potStates.last?.text, empty)
    }
}

// Siri 가 말하는 남은 분 · Siri 로 고르는 요리
final class SiriCookTests: XCTestCase {

    /// 30초가 남아도 "0분"이라고 하지 않는다 — 올림한다
    func testMinutesRoundUp() {
        XCTAssertEqual(CookSession.minutes(0), 0)
        XCTAssertEqual(CookSession.minutes(30), 1)
        XCTAssertEqual(CookSession.minutes(60), 1)
        XCTAssertEqual(CookSession.minutes(61), 2)
        XCTAssertEqual(CookSession.minutes(-5), 0)
    }

    /// Siri 로 고르는 요리는 모두 실제 레시피다 (없으면 "시작"이 아무 일도 하지 않는다)
    func testEveryRecipeChoiceExists() {
        for choice in [RecipeChoice.aglioOlio, .tomatoCream, .kimchiStew, .doenjangStew] {
            XCTAssertNotNil(RecipeDB.all.first { $0.id == choice.rawValue }, choice.rawValue)
        }
    }

    /// 시작하자마자 Siri 가 말하는 "먼저 할 일"이 있고, 남은 분은 시간표 전체와 같다
    @MainActor
    func testStartedSessionHasFirstStepAndFullTime() throws {
        let recipe = try XCTUnwrap(RecipeDB.all.first)
        let session = CookSession()
        session.prepare(recipe)
        session.begin()
        defer { session.reset() }
        XCTAssertNotNil(session.activeHandsSteps.first ?? session.firstStep)
        XCTAssertEqual(session.minutesLeft, CookSession.minutes(session.plan.total))
    }
}

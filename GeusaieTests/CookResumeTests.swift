import XCTest
@testable import Geusaie

/// 요리하다 앱이 꺼져도 이어 하고, 마이크를 끈 선택은 다음 요리에도 남는다.
@MainActor
final class CookResumeTests: XCTestCase {
    private let suite = "CookResumeTests"
    private lazy var defaults = UserDefaults(suiteName: suite)!

    override func setUp() async throws { defaults.removePersistentDomain(forName: suite) }
    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    /// 돌던 요리: 끝낸 일과 흐른 시간이 그대로다.
    func testRunningCookComesBack() {
        let before = CookSession(saved: defaults)
        before.start(RecipeDB.all[0])
        before.advance()
        before.save()
        XCTAssertFalse(before.state.doneAt.isEmpty)

        let after = CookSession(saved: defaults)
        XCTAssertEqual(after.recipe?.id, before.recipe?.id)
        XCTAssertEqual(after.phase, before.phase)
        XCTAssertEqual(after.state.doneAt, before.state.doneAt)
        XCTAssertEqual(after.state.startedAt, before.state.startedAt)
    }

    /// 멈춰 둔 요리: 멈춘 그 초에서 기다린다.
    func testPausedCookComesBackPaused() {
        let before = CookSession(saved: defaults)
        before.start(RecipeDB.all[0], at: 90)
        before.pause()
        before.save()

        let after = CookSession(saved: defaults)
        XCTAssertEqual(after.phase, before.phase)
        XCTAssertEqual(after.elapsed, before.elapsed)
        XCTAssertEqual(after.state.prepProgress, before.state.prepProgress)
    }

    /// 시작 전 · 나간 요리 · 끝난 요리는 이어 하지 않는다.
    func testNothingToResume() {
        let session = CookSession(saved: defaults)
        session.prepare(RecipeDB.all[0])
        session.save()
        XCTAssertNil(CookSession(saved: defaults).recipe)

        session.begin(); session.save()
        XCTAssertNotNil(CookSession(saved: defaults).recipe)
        session.finish(); session.save()
        XCTAssertNil(CookSession(saved: defaults).recipe)

        session.start(RecipeDB.all[0]); session.save()
        session.reset(); session.save()
        XCTAssertNil(CookSession(saved: defaults).recipe)
    }

    /// 세 시간이 지난 요리는 지난 저녁이다.
    func testOldCookIsForgotten() throws {
        let cook = try XCTUnwrap(SavedCook(recipe: RecipeDB.all[0], phase: .paused(elapsed: 60), state: CookState(),
                                           interrupted: [], lastAccrual: 60))
        let then = Date()
        cook.write(to: defaults, at: then)
        XCTAssertEqual(SavedCook.read(from: defaults, at: then.addingTimeInterval(SavedCook.keeps - 60)), cook)
        XCTAssertNil(SavedCook.read(from: defaults, at: then.addingTimeInterval(SavedCook.keeps + 60)))
        XCTAssertNil(SavedCook.read(from: defaults, at: then), "오래된 것은 지운다")
    }

    func testMicChoiceIsRemembered() {
        let first = VoiceCue(defaults: defaults)
        XCTAssertFalse(first.userTurnedOff, "처음에는 켜는 쪽")
        first.turnOff()
        XCTAssertTrue(VoiceCue(defaults: defaults).userTurnedOff)
    }
}

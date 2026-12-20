import SwiftUI
import UIKit
import Combine
import UserNotifications
import AudioToolbox
import LeeoKit

// MARK: - 조리 세션 엔진
//
// 시계 하나로 모든 걸 파생시키지 않는다. 실제 부엌이 그렇지 않기 때문이다.
//
// - **냄비**는 내가 시작 동작을 해야 돌기 시작하고, 한번 돌면 사람을 기다려 주지 않는다.
//   면이 다 삶기면 그 순간이 곧 건지는 마감이다(deadline).
// - **도마 일**은 손이 비는 동안에만 는다. 냄비가 부르면 하던 데서 멈췄다가,
//   돌아와서 이어서 한다. 시각이 아니라 '얼마나 했나'로 센다.
//
// 그래서 상태는 실제로 한 일(시작 시각·끝낸 시각·도마 일 진행량)뿐이고,
// 화면에 그리는 시간표(Plan)는 그 상태에서 매번 계산해 낸다.

@MainActor
final class CookSession: ObservableObject {
    /// 홈 화면의 진짜 세션 — Siri 가 앱을 열지 않고 시작하거나 남은 시간을 물을 때도 같은 것을 쓴다 (→ GeusaieShortcuts)
    /// 앱이 꺼졌다 켜져도 하던 요리를 이어 간다 (→ SavedCook)
    static let home = CookSession(saved: isDemoRun ? nil : .standard)

    @Published private(set) var recipe: Recipe?
    @Published private(set) var phase: Phase = .idle
    @Published var now: Date = Date()

    /// 실제로 한 일 — 이것만이 진짜 상태다
    @Published private(set) var state = CookState()
    /// 냄비 때문에 끊겼던 도마 일 (돌아오면 '이어서')
    @Published private(set) var interrupted: Set<String> = []
    /// 손이 빈 채 냄비만 기다리다 "다음"을 부른 냄비 — 벌써 다 됐는지 물어본다 (→ CookView)
    @Published var askedPot: RecipeStep?

    enum Phase: Equatable {
        case idle
        case ready                      // 레시피를 열어두고, 시작 버튼을 기다리는 중
        case running(startedAt: Date)
        case paused(elapsed: Int)
        case done
    }

    private var ticker: AnyCancellable?
    /// 워치로 지금 부엌을 비추는 세션인가 — 홈 화면의 진짜 세션만. 미리보기 세션은 비추지 않는다.
    var mirrorsToWatch = false
    private var lastAccrual = 0
    private var finishedAt: Int?
    /// 하던 요리를 적어 두는 곳 — 홈 화면의 진짜 세션만. 미리보기 세션은 적지 않는다.
    private let saved: UserDefaults?
    private var lastSaved: SavedCook?

    /// 스크린샷용 데모 실행인가 — 이때는 알림을 걸지 않는다.
    /// (알림을 예약하면 권한 요청이 큐에 남아 팝업이 화면을 가린다)
    private static var isDemoRun: Bool {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "demoRecipe") != nil
        #else
        return false
        #endif
    }

    init(saved: UserDefaults? = nil) {
        self.saved = saved
        ticker = Timer.publish(every: 0.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] date in self?.tick(date) }
        if !Self.isDemoRun {
            UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
        restore()
    }

    // MARK: 시간

    var isActive: Bool {
        if case .running = phase { return true }
        return false
    }

    /// 요리를 시작한 뒤 흐른 시간. 기다리는 동안에도 흐른다 — 냄비가 그러니까.
    var elapsed: Int {
        switch phase {
        case .idle, .ready: return 0
        case .running(let s): return max(0, Int(now.timeIntervalSince(s)))
        case .paused(let e): return e
        case .done: return finishedAt ?? 0
        }
    }

    var cookingElapsed: Int { elapsed }

    /// 지금 상태에서 계산해 낸 시간표 — 냄비가 늦어지면 뒤따르는 것도 같이 밀린다
    var plan: Plan {
        guard let recipe else { return Plan(RecipeDB.all[0], CookState()) }
        var s = state
        s.now = elapsed
        return Plan(recipe, s)
    }

    /// 다 됐을 때의 예상 시각 ("18:45", "00:36") — 24시간 표기. 옆 칸의 걸린 시간("0:36")과 헷갈리지 않게 시는 늘 두 자리.
    /// 오전/오후를 붙이면 칸이 좁아 잘리고, 로케일 포맷터에서 잔재 글자가 남는다.
    var finishClock: String {
        let left = max(0, plan.total - elapsed)
        let at = Date().addingTimeInterval(TimeInterval(left))
        return Self.clockFormat.string(from: at)
    }

    private static let clockFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    // MARK: 두 계층 — 지금 무엇을 해야 하는가

    /// 지금 차례가 된, 냄비에 매인 내 동작. 이게 있으면 도마 일은 멈춘다.
    var dueAction: RecipeStep? { dueActions.first }

    /// 차례가 된 냄비 동작 전부 — 늦으면 상하는 것부터
    private var dueActions: [RecipeStep] {
        guard let recipe else { return [] }
        let p = plan
        let e = elapsed
        let due = recipe.chains.flatMap { chain -> [RecipeStep] in
            var out: [RecipeStep] = []
            for (i, step) in chain.enumerated() where step.role == .action {
                if state.doneAt[step.id] != nil { continue }
                // 앞의 일이 끝나야 차례가 온다
                if i > 0, state.doneAt[chain[i - 1].id] == nil { continue }
                if p.start(step) <= e { out.append(step) }
            }
            return out
        }
        // 늦으면 상하는 것부터, 그다음은 먼저 차례가 온 것부터
        return due.sorted {
            $0.deadline == $1.deadline ? p.start($0) < p.start($1) : $0.deadline
        }
    }

    /// 지금 하고 있는(또는 돌아가서 이어 할) 도마 일
    var currentPrep: RecipeStep? {
        recipe?.preps.first { state.doneAt[$0.id] == nil }
    }

    /// 그 도마 일을 얼마나 했나 (초)
    func progress(of step: RecipeStep) -> Int { state.prepProgress[step.id] ?? 0 }

    /// 도마 일을 다 채워 놓고 "다음" 한 마디를 기다리는 중인가
    var isWaitingForNext: Bool {
        guard dueAction == nil, let prep = currentPrep else { return false }
        return progress(of: prep) >= prep.duration
    }

    /// 마감을 넘긴 냄비 일 — 면이 퍼지는 중이니 숨기지 않는다
    func isOverdue(_ step: RecipeStep) -> Bool {
        guard step.role == .action, step.deadline, state.doneAt[step.id] == nil else { return false }
        return elapsed > plan.start(step) + step.duration
    }

    /// 지금 냄비가 혼자 돌고 있는 것
    var runningCooks: [RecipeStep] {
        guard let recipe else { return [] }
        return recipe.steps.filter {
            $0.role == .cook && state.startedAt[$0.id] != nil && state.doneAt[$0.id] == nil
        }
    }

    /// 냄비마다 지금 무슨 상태인가 — 항상 전부 보여준다
    struct PotState: Identifiable {
        enum Kind { case empty, cooking, handsOn, finished }
        let lane: String
        let kind: Kind
        let step: RecipeStep?
        let remaining: Int
        let total: Int
        let text: String
        var id: String { lane }
    }

    var potStates: [PotState] {
        guard let recipe else { return [] }
        return recipe.potLanes.enumerated().map { index, lane in
            // 시작 전에는 아무 냄비도 올라가 있지 않다
            if isReady {
                return PotState(lane: lane, kind: .empty, step: nil,
                                remaining: 0, total: 0, text: String(localized: "비어 있음"))
            }
            let chain = index < recipe.chains.count ? recipe.chains[index] : []

            // 냄비가 혼자 도는 중 — 지켜야 하는 시계
            if let cook = chain.first(where: {
                $0.role == .cook && state.startedAt[$0.id] != nil && state.doneAt[$0.id] == nil
            }) {
                return PotState(lane: lane, kind: .cooking, step: cook,
                                remaining: countdown(for: cook), total: cook.duration,
                                text: progressivePhrase(cook))
            }
            // 내 손이 거기 붙어 있는 중
            if let due = dueAction, due.lane == lane {
                // 무엇을 하는지는 위 카드가 이미 크게 말해 준다. 여기서는 짧게.
                return PotState(lane: lane, kind: .handsOn, step: due,
                                remaining: 0, total: due.duration,
                                text: String(localized: "내가 하는 중"))
            }
            // 다 썼다
            if !chain.isEmpty, chain.allSatisfy({ state.doneAt[$0.id] != nil }) {
                return PotState(lane: lane, kind: .finished, step: nil,
                                remaining: 0, total: 0, text: String(localized: "다 썼어요"))
            }
            // 앞의 일은 끝났고 다음 차례를 기다린다 — 볶아 둔 마늘이 든 팬은 비어 있지 않다
            let started = chain.contains { state.doneAt[$0.id] != nil }
            return PotState(lane: lane, kind: .empty, step: nil, remaining: 0, total: 0,
                            text: started ? String(localized: "기다리는 중") : String(localized: "비어 있음"))
        }
    }

    /// 다음에 닥칠 냄비 일 (손이 빈 순간의 안내용)
    var nextAction: RecipeStep? {
        guard let recipe else { return nil }
        let p = plan
        let e = elapsed
        return recipe.steps
            .filter { $0.role == .action && state.doneAt[$0.id] == nil && p.start($0) > e }
            .min { p.start($0) < p.start($1) }
    }

    /// 이 다음에 내가 할 일 — 미리 알면 준비가 된다
    var upNext: RecipeStep? {
        guard let recipe else { return nil }
        if dueAction != nil { return nil }          // 그때는 '하던 일'을 대신 보여준다
        if let next = nextAction { return next }
        guard let current = currentPrep else { return nil }
        return recipe.preps.first { $0.id != current.id && state.doneAt[$0.id] == nil }
    }

    /// 손으로 할 일이 다 끝났는가
    var allHandsDone: Bool {
        guard let recipe else { return false }
        return recipe.steps.filter(\.needsHands).allSatisfy { state.doneAt[$0.id] != nil }
    }

    // MARK: 상태 조회 (타임라인·체크리스트용)

    func status(of step: RecipeStep) -> StepStatus {
        if state.doneAt[step.id] != nil { return .done }
        switch step.role {
        case .cook:
            return state.startedAt[step.id] != nil ? .active : .upcoming
        case .action:
            return dueAction?.id == step.id ? .active : .upcoming
        case .prep:
            if dueAction == nil, currentPrep?.id == step.id { return .active }
            return progress(of: step) > 0 ? .active : .upcoming
        }
    }

    /// 지금 손이 붙잡혀 있는 일 (냄비 일이 우선, 없으면 도마 일)
    var activeHandsSteps: [RecipeStep] {
        if let due = dueAction { return [due] }
        if let prep = currentPrep { return [prep] }
        return []
    }

    /// 한 일에 남은 초. 도마 일은 '내가 더 해야 할 분량', 냄비 일은 '시계가 남긴 시간'.
    func countdown(for step: RecipeStep) -> Int {
        if state.doneAt[step.id] != nil { return 0 }
        if step.isPrep { return max(0, step.duration - progress(of: step)) }
        if step.role == .cook, let began = state.startedAt[step.id] {
            return max(0, began + step.duration - elapsed)
        }
        return max(0, plan.start(step) + step.duration - elapsed)
    }

    // MARK: 제어

    /// 레시피를 열어만 둔다 — 시계는 아직 돌지 않는다.
    /// 물을 올릴 준비가 됐을 때 begin()으로 시작한다.
    func prepare(_ recipe: Recipe) {
        self.recipe = recipe
        state = CookState()
        interrupted = []
        finishedAt = nil
        lastAccrual = 0
        phase = .ready
    }

    /// 요리 시작 — 여기서부터 냄비의 시계가 돈다
    func begin() {
        guard case .ready = phase, recipe != nil else { return }
        runFrom(0)
        haptic(.success)
        LeeoAnalyticsCenter.track(.custom(name: "cook_started", parameters: [:]))
    }

    /// 시작 전인가 (준비 화면)
    var isReady: Bool {
        if case .ready = phase { return true }
        return false
    }

    /// 시작하면 가장 먼저 할 일
    var firstStep: RecipeStep? {
        guard let recipe else { return nil }
        let p = recipe.previewPlan
        return recipe.steps.filter(\.needsHands).min { p.start($0) < p.start($1) }
    }

    /// at: 이미 흘러간 초부터 시작(스크린샷·디버그용, 기본 0)
    func start(_ recipe: Recipe, at elapsed: Int = 0) {
        self.recipe = recipe
        state = CookState(now: elapsed)
        interrupted = []
        finishedAt = nil
        lastAccrual = elapsed

        // 데모로 중간부터 열면, 그 시각까지 계획된 일은 해둔 것으로 본다
        if elapsed > 0 {
            let preview = Plan(recipe, CookState())
            for step in recipe.steps where preview.end(step) <= elapsed {
                state.startedAt[step.id] = preview.start(step)
                state.doneAt[step.id] = preview.end(step)
                if step.isPrep { state.prepProgress[step.id] = step.duration }
            }
            for step in recipe.steps
            where state.doneAt[step.id] == nil && preview.start(step) <= elapsed {
                state.startedAt[step.id] = preview.start(step)
                if step.isPrep {
                    state.prepProgress[step.id] = max(0, elapsed - preview.start(step))
                }
            }
        }

        runFrom(elapsed)
        haptic(.success)
    }

    private func runFrom(_ t: Int) {
        let started = Date().addingTimeInterval(-TimeInterval(t))
        phase = .running(startedAt: started)
        lastAccrual = t
        rescheduleNotifications()
        UIApplication.shared.isIdleTimerDisabled = true
    }

    /// "다음" — 지금 하고 있는 일을 끝냈다고 알린다.
    /// 냄비 일이 걸려 있으면 그것부터 지우고, 아니면 도마 일을 끝낸다.
    /// 손은 비고 냄비만 도는 중이면, 잘못 눌러 시계가 날아가지 않게 먼저 묻는다.
    func advance() {
        if case .paused = phase { resume(); return }
        guard case .running = phase, let recipe else { return }
        let e = elapsed

        if let due = dueAction {
            completeAction(due, in: recipe, at: e)
        } else if let prep = currentPrep {
            state.doneAt[prep.id] = e
            if state.startedAt[prep.id] == nil { state.startedAt[prep.id] = e }
            haptic(.success)
        } else if let pot = runningCooks.min(by: { countdown(for: $0) < countdown(for: $1) }) {
            askedPot = pot
            return
        }

        if allHandsDone && runningCooks.isEmpty { finish() }
    }

    /// 냄비가 시계보다 먼저 다 됐다 (물이 일찍 끓었을 때) — 지금 끝내고 다음 동작으로 넘어간다
    func finishPotEarly(_ pot: RecipeStep) {
        guard case .running = phase, state.startedAt[pot.id] != nil, state.doneAt[pot.id] == nil else { return }
        state.doneAt[pot.id] = elapsed
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.alarmID(pot)])
        haptic(.success)
        if allHandsDone && runningCooks.isEmpty { finish() }
    }

    private static func alarmID(_ cook: RecipeStep) -> String { "cook-\(cook.id)" }

    /// 냄비 동작 하나를 끝낸다. 그 동작이 냄비를 걸어두는 일이었다면, 지금부터 냄비가 돈다.
    private func completeAction(_ due: RecipeStep, in recipe: Recipe, at e: Int) {
        state.doneAt[due.id] = e
        if state.startedAt[due.id] == nil { state.startedAt[due.id] = plan.start(due) }
        if let chain = recipe.chains.first(where: { c in c.contains { $0.id == due.id } }),
           let idx = chain.firstIndex(where: { $0.id == due.id }),
           idx + 1 < chain.count, chain[idx + 1].role == .cook {
            let cook = chain[idx + 1]
            state.startedAt[cook.id] = e
            scheduleCookAlarm(cook, from: e)
        }
        haptic(.success)
    }

    /// 워치 · 알림의 [다음 단계] — '이 일을 끝냈다'.
    /// 화면이 꺼져 있던 사이의 일을 먼저 따라잡고, 그 일이 아직 내 차례일 때만 끝낸다.
    /// (젖은 손으로 두 번 눌러도 다음 일까지 건너뛰지 않는다)
    func complete(stepID: String) {
        tick(Date())
        guard case .running = phase, let recipe else { return }
        if let due = dueActions.first(where: { $0.id == stepID }) {
            completeAction(due, in: recipe, at: elapsed)
            if allHandsDone && runningCooks.isEmpty { finish() }
        } else if activeHandsSteps.first?.id == stepID {
            advance()
        }
        if mirrorsToWatch { CookRemote.shared.publish(watchSnapshot) }
    }

    /// 단계 종료 — "다음"과 같다
    func endCurrentStage() { advance() }

    /// 더 넘길 게 없는 마지막인가 (버튼이 '완성 처리'가 되는 시점)
    var isLastStage: Bool {
        guard recipe != nil else { return true }
        if dueAction != nil || currentPrep != nil { return false }
        return runningCooks.isEmpty
    }

    func pause() {
        guard case .running = phase else { return }
        phase = .paused(elapsed: elapsed)
        cancelNotifications()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func resume() {
        guard case .paused(let e) = phase else { return }
        runFrom(e)
    }

    func finish() {
        finishedAt = elapsed
        phase = .done
        cancelNotifications()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func reset() {
        recipe = nil
        phase = .idle
        state = CookState()
        interrupted = []
        finishedAt = nil
        cancelNotifications()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // MARK: 틱 — 냄비는 저절로, 도마 일은 손이 빌 때만

    private func tick(_ date: Date) {
        now = date
        defer {
            if mirrorsToWatch { CookRemote.shared.publish(watchSnapshot) }
            save()
        }
        guard case .running = phase, let recipe else { return }
        let e = elapsed
        state.now = e

        // 1) 다 된 냄비는 스스로 끝난다 (그 순간이 다음 동작의 마감)
        for cook in recipe.steps where cook.role == .cook {
            if let began = state.startedAt[cook.id], state.doneAt[cook.id] == nil,
               e >= began + cook.duration {
                state.doneAt[cook.id] = began + cook.duration
                haptic(.warning)
            }
        }

        // 2) 흐른 만큼 도마 일에 적립. 냄비 일이 걸려 있으면 손이 거기 가 있으니 안 는다.
        let delta = e - lastAccrual
        if delta > 0 {
            lastAccrual = e
            let blocked = dueAction != nil
            if let prep = currentPrep {
                if blocked {
                    if progress(of: prep) > 0 { interrupted.insert(prep.id) }
                } else {
                    let soFar = progress(of: prep)
                    if state.startedAt[prep.id] == nil { state.startedAt[prep.id] = e }
                    if soFar < prep.duration {
                        state.prepProgress[prep.id] = min(prep.duration, soFar + delta)
                    }
                }
            }
        }

        // 3) 손도 끝나고 냄비도 다 돌았으면 완성
        if allHandsDone && runningCooks.isEmpty {
            finishedAt = e
            phase = .done
            AudioServicesPlaySystemSound(1005)
            haptic(.success)
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    // MARK: 이어 하기 — 앱이 꺼져도 냄비는 돈다
    //
    // 실제로 한 일(CookState)과 시작 시각만 적어 두면, 다시 켰을 때 화면이 꺼져 있던 사이처럼 따라잡는다.
    // 바뀐 것이 있을 때만 쓰고, 요리가 끝나거나 나가면 지운다.

    func save() {
        guard let saved else { return }
        let cook = SavedCook(recipe: recipe, phase: phase, state: state,
                             interrupted: interrupted, lastAccrual: lastAccrual)
        guard cook != lastSaved else { return }
        lastSaved = cook
        if let cook { cook.write(to: saved) } else { SavedCook.clear(saved) }
    }

    private func restore() {
        guard let saved, let cook = SavedCook.read(from: saved),
              let recipe = RecipeDB.all.first(where: { $0.id == cook.recipeID }) else { return }
        self.recipe = recipe
        state = cook.state
        interrupted = cook.interrupted
        lastAccrual = cook.lastAccrual
        lastSaved = cook
        if let startedAt = cook.startedAt {
            phase = .running(startedAt: startedAt)
            now = Date()
            rescheduleNotifications()
            UIApplication.shared.isIdleTimerDisabled = true
        } else {
            phase = .paused(elapsed: cook.state.now)
        }
    }

    // MARK: 워치 — 지금 부엌 한 장
    //
    // 바뀐 것이 있을 때만 보낸다(CookRemote 가 같은 장은 거른다). 그래서 매초 줄어드는 숫자는 담지 않고,
    // 냄비가 끝나는 '시각'을 담는다 — 워치가 그 시각까지 혼자 센다.

    var watchSnapshot: CookSnapshot? {
        guard let recipe else { return nil }
        let running: Bool
        let base: Date
        switch phase {
        case .running(let startedAt): running = true; base = startedAt
        case .paused: running = false; base = now
        default: return nil
        }
        let hands = activeHandsSteps.first
        let due = dueAction
        let pots = potStates.map { pot -> CookSnapshot.Pot in
            var endsAt: Date?
            if running, pot.kind == .cooking, let step = pot.step, let began = state.startedAt[step.id] {
                endsAt = base.addingTimeInterval(TimeInterval(began + step.duration))
            }
            return CookSnapshot.Pot(lane: pot.lane, colorIndex: recipe.laneIndex(pot.lane), text: pot.text,
                                    endsAt: endsAt, remaining: running ? 0 : pot.remaining)
        }
        let alarms = running ? recipe.steps.compactMap { cook -> CookSnapshot.Alarm? in
            guard cook.role == .cook, let began = state.startedAt[cook.id], state.doneAt[cook.id] == nil else { return nil }
            let at = base.addingTimeInterval(TimeInterval(began + cook.duration))
            guard at > Date() else { return nil }
            return alarm(for: cook, in: recipe, at: at)
        } : []
        return CookSnapshot(
            recipe: "\(recipe.emoji) \(recipe.name)",
            nowTitle: hands.map { "\($0.emoji) \($0.name)" } ?? String(localized: "손은 다 했어요 — 냄비만 기다리면 돼요"),
            nowUrgent: due.map { $0.deadline || isOverdue($0) } ?? false,
            nowStepID: hands?.id,
            running: running,
            pots: pots,
            alarms: alarms)
    }

    /// 냄비가 다 되는 순간의 알림 한 통 — 아이폰이 거는 것과 워치가 거는 것이 같은 글이다
    private func alarm(for cook: RecipeStep, in recipe: Recipe, at: Date) -> CookSnapshot.Alarm {
        // 그 냄비에서 다음에 할 동작 = 이 시간이 끝나는 순간의 마감
        let chain = recipe.chains.first { c in c.contains { $0.id == cook.id } } ?? []
        let idx = chain.firstIndex { $0.id == cook.id } ?? 0
        let next = idx + 1 < chain.count ? chain[idx + 1] : nil
        return CookSnapshot.Alarm(
            id: Self.alarmID(cook), at: at,
            title: String(localized: "\(cook.emoji) \(cook.name) 다 됐어요"),
            body: next.map { String(localized: "\($0.emoji) \($0.name) — 지금 하세요") } ?? String(localized: "보러 오세요"),
            urgent: next?.deadline ?? false,
            stepID: next.flatMap { $0.role == .action ? $0.id : nil })
    }

    // MARK: 스크럽 — 드래그로 진행 상황 이동

    private var resumeRunningAfterScrub = false

    func beginScrub() {
        resumeRunningAfterScrub = isActive
        phase = .paused(elapsed: elapsed)
        cancelNotifications()
    }

    func updateScrub(toFraction f: Double) {
        let total = plan.total
        let clamped = min(max(f, 0), 1)
        phase = .paused(elapsed: Int((Double(total) * clamped).rounded()))
    }

    func endScrub() {
        if resumeRunningAfterScrub { runFrom(elapsed) }
        resumeRunningAfterScrub = false
    }

    // MARK: 알림 — 냄비가 다 됐을 때만 부른다
    //
    // 도마 일은 시각에 매이지 않으니 알리지 않는다. 재촉할 이유가 없다.

    private func rescheduleNotifications() {
        cancelNotifications()
        guard !Self.isDemoRun else { return }
        guard let recipe else { return }
        for cook in recipe.steps where cook.role == .cook {
            guard let began = state.startedAt[cook.id], state.doneAt[cook.id] == nil else { continue }
            scheduleCookAlarm(cook, from: began)
        }
    }

    private func scheduleCookAlarm(_ cook: RecipeStep, from began: Int) {
        guard !Self.isDemoRun, let recipe else { return }
        let after = TimeInterval(began + cook.duration - elapsed)
        guard after > 1 else { return }

        let a = alarm(for: cook, in: recipe, at: Date().addingTimeInterval(after))
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: after, repeats: false)
        UNUserNotificationCenter.current()
            .add(UNNotificationRequest(identifier: a.id, content: CookRemote.content(for: a), trigger: trigger))
    }

    private func cancelNotifications() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }

    private func haptic(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }
}

// MARK: - 적어 둔 요리 한 장

/// 돌고 있거나 멈춰 둔 요리. 시작 전 · 끝난 요리는 적지 않는다.
struct SavedCook: Codable, Equatable {
    private static let key = "cook.saved"
    private static let writtenKey = "cook.savedAt"
    /// 이보다 오래된 것은 이미 끝난 저녁이다 — 이어 하지 않고 지운다.
    static let keeps: TimeInterval = 3 * 60 * 60

    let recipeID: String
    /// 돌고 있으면 시작 시각, 멈춰 두었으면 nil (그때까지 흐른 초는 state.now)
    let startedAt: Date?
    let state: CookState
    let interrupted: Set<String>
    let lastAccrual: Int

    init?(recipe: Recipe?, phase: CookSession.Phase, state: CookState, interrupted: Set<String>, lastAccrual: Int) {
        guard let recipe else { return nil }
        var state = state
        switch phase {
        case .running(let startedAt): self.startedAt = startedAt; state.now = 0     // 시각은 startedAt 이 안다
        case .paused(let elapsed): startedAt = nil; state.now = elapsed
        default: return nil
        }
        recipeID = recipe.id
        self.state = state
        self.interrupted = interrupted
        self.lastAccrual = lastAccrual
    }

    func write(to defaults: UserDefaults, at date: Date = Date()) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
        defaults.set(date, forKey: Self.writtenKey)
    }

    static func read(from defaults: UserDefaults, at now: Date = Date()) -> SavedCook? {
        guard let data = defaults.data(forKey: key), let written = defaults.object(forKey: writtenKey) as? Date,
              now.timeIntervalSince(written) < keeps,
              let cook = try? JSONDecoder().decode(SavedCook.self, from: data) else {
            clear(defaults)
            return nil
        }
        return cook
    }

    static func clear(_ defaults: UserDefaults) {
        defaults.removeObject(forKey: key)
        defaults.removeObject(forKey: writtenKey)
    }
}

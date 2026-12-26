import AppIntents
import Combine
import LeeoKit

// MARK: - 단축어 · Siri — "그사이에에서 알리오 올리오 만들기"
//
// 요리 직전엔 손이 바쁘다. Siri 나 단축어로 바로 그 요리의 조리 화면을 연다.
// 열기만 하고 시계는 돌리지 않는다 — 물을 올릴 준비가 됐을 때 '요리 시작'을 누르는 흐름은 그대로다.
//
// Siri · 단축어는 그사이에 Pro 다(페이월 전 빌드를 받은 사람은 그대로 쓴다). Pro 가 아니어도 무료 요리는
// 그대로 열고, 연 다음에 Pro 를 안내한다 — 말한 것이 허공에 사라지지 않게 (→ RecipeListView.openFromShortcut).

/// 단축어에서 고를 수 있는 요리 — rawValue 는 RecipeDB 의 id
enum RecipeChoice: String, AppEnum {
    case aglioOlio = "aglio-olio"
    case tomatoCream = "tomato-cream"
    // 레시피 팩 (Pro). Pro 가 아니면 열지 않고 Pro 안내가 뜬다 (→ RecipeListView.openFromShortcut)
    case kimchiStew = "kimchi-stew"
    case doenjangStew = "doenjang-stew"

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "요리"
    static var caseDisplayRepresentations: [RecipeChoice: DisplayRepresentation] = [
        .aglioOlio: "알리오 올리오",
        .tomatoCream: "토마토 크림 파스타",
        .kimchiStew: "김치찌개와 계란말이",
        .doenjangStew: "된장찌개와 애호박전",
    ]
}

struct OpenRecipeIntent: AppIntent {
    static var title: LocalizedStringResource = "요리 열기"
    static var description = IntentDescription("고른 요리의 조리 화면을 열어요. 시작 버튼을 누르면 타이머가 돌아요.")
    static var openAppWhenRun = true

    @Parameter(title: "요리", description: "조리 화면을 열 요리")
    var recipe: RecipeChoice

    init() {}

    init(recipe: RecipeChoice) {
        self.recipe = recipe
    }

    /// 목록에서 손으로 요리를 열었을 때 Siri 에 알린다 — 자주 여는 요리를 Siri 가 먼저 떠올린다.
    static func donate(_ recipeID: String) {
        guard let choice = RecipeChoice(rawValue: recipeID) else { return }
        IntentDonationManager.shared.donate(intent: OpenRecipeIntent(recipe: choice))
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        RecipeRouter.shared.pendingRecipeID = recipe.rawValue
        return .result()
    }
}

// MARK: - 앱을 열지 않고 — "그사이에 알리오 올리오 시작" · "그사이에 남은 시간"
//
// 홈 화면과 같은 세션(CookSession.home)을 돌린다. 앱을 열면 그 요리가 그대로 이어진다.
// 냄비 알림 · 워치도 앱에서 시작한 것과 똑같이 걸린다.

/// Siri 가 읽어 주는 실패 이유
enum CookIntentError: Error, CustomLocalizedStringResourceConvertible {
    case needsPro
    case packLocked(String)
    case busy(String)
    case notCooking

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .needsPro: "Siri로 요리를 시작하고 묻는 건 그사이에 Pro에서 할 수 있어요."
        case .packLocked(let name): "\(name)은 레시피 팩 요리예요. 그사이에 Pro에서 열 수 있어요."
        case .busy(let name): "지금 \(name)을 요리하고 있어요. 끝낸 뒤에 시작해 주세요."
        case .notCooking: "지금 요리하고 있지 않아요."
        }
    }
}

extension CookSession {
    /// Siri 가 말하는 분 — 남은 초를 올림한다 (30초 남았으면 1분)
    nonisolated static func minutes(_ seconds: Int) -> Int { max(0, (seconds + 59) / 60) }

    /// 다 될 때까지 남은 분
    var minutesLeft: Int { Self.minutes(plan.total - elapsed) }
}

struct StartCookIntent: AppIntent {
    static var title: LocalizedStringResource = "요리 시작"
    static var description = IntentDescription("앱을 열지 않고 고른 요리의 타이머를 시작해요. 먼저 할 일을 알려 주고, 다 되는 시각을 돌려줘요.")
    static var openAppWhenRun = false

    @Parameter(title: "요리", description: "시작할 요리")
    var recipe: RecipeChoice

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$recipe) 시작")
    }

    init() {}

    init(recipe: RecipeChoice) {
        self.recipe = recipe
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Date> & ProvidesDialog {
        guard let dish = RecipeDB.all.first(where: { $0.id == recipe.rawValue }) else { throw CookIntentError.notCooking }
        let purchases = Purchases.shared
        await purchases.refreshEntitlements()
        guard purchases.allows(.siri) else { throw CookIntentError.needsPro }
        guard purchases.allows(dish) else { throw CookIntentError.packLocked(dish.name) }

        let session = CookSession.home
        if session.isActive || session.phase.isPaused {
            guard session.recipe == dish else { throw CookIntentError.busy(session.recipe?.name ?? dish.name) }
            let finish = Date().addingTimeInterval(TimeInterval(session.minutesLeft * 60))
            let minutes = session.minutesLeft
            return .result(value: finish, dialog: "이미 \(dish.name)을 요리하고 있어요. \(minutes)분 남았어요.")
        }
        session.prepare(dish)
        session.begin()
        // 워치 · 알림의 [다음 단계]가 이 세션을 넘긴다 (화면이 없어도)
        session.mirrorsToWatch = true
        CookRemote.shared.session = session
        LeeoAnalyticsCenter.track(.custom(name: "cook_started_siri", parameters: [:]))

        let finish = Date().addingTimeInterval(TimeInterval(session.plan.total))
        let minutes = session.minutesLeft
        let first = session.activeHandsSteps.first?.name ?? session.firstStep?.name ?? ""
        return .result(value: finish, dialog: "\(dish.name) 시작했어요. 먼저 \(first). 다 되기까지 \(minutes)분이에요.")
    }
}

struct CookTimeLeftIntent: AppIntent {
    static var title: LocalizedStringResource = "남은 시간"
    static var description = IntentDescription("요리가 다 되기까지 몇 분 남았는지와 지금 할 일을 알려 줘요. 남은 분을 돌려줘요.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let purchases = Purchases.shared
        await purchases.refreshEntitlements()
        guard purchases.allows(.siri) else { throw CookIntentError.needsPro }
        let session = CookSession.home
        guard session.isActive || session.phase.isPaused, session.recipe != nil else { throw CookIntentError.notCooking }
        let minutes = session.minutesLeft
        // 냄비가 돌고 있으면 가장 먼저 끝나는 냄비를 함께 말한다
        if let pot = session.runningCooks.min(by: { session.countdown(for: $0) < session.countdown(for: $1) }) {
            let potMinutes = CookSession.minutes(session.countdown(for: pot))
            return .result(value: minutes, dialog: "다 되기까지 \(minutes)분 남았어요. \(pot.name)은 \(potMinutes)분 뒤에 끝나요.")
        }
        if let now = session.activeHandsSteps.first {
            return .result(value: minutes, dialog: "다 되기까지 \(minutes)분 남았어요. 지금 할 일은 \(now.name)예요.")
        }
        return .result(value: minutes, dialog: "다 되기까지 \(minutes)분 남았어요.")
    }
}

extension CookSession.Phase {
    var isPaused: Bool {
        if case .paused = self { return true }
        return false
    }
}

struct GeusaieShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartCookIntent(),
            phrases: [
                "\(.applicationName)에서 요리 시작해 줘",
                "\(.applicationName) \(\.$recipe) 시작",
                "\(.applicationName)로 \(\.$recipe) 타이머 시작",
                "\(.applicationName) 요리 시작",
            ],
            shortTitle: "요리 시작",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: CookTimeLeftIntent(),
            phrases: [
                "\(.applicationName) 요리 얼마나 남았어",
                "\(.applicationName) 남은 시간",
                "\(.applicationName) 몇 분 남았어",
            ],
            shortTitle: "남은 시간",
            systemImageName: "hourglass"
        )
        AppShortcut(
            intent: OpenRecipeIntent(),
            phrases: [
                "\(.applicationName)에서 요리 열어 줘",
                "\(.applicationName)에서 \(\.$recipe) 만들기",
                "\(.applicationName)로 \(\.$recipe) 요리하기",
                "\(.applicationName)로 요리하기",
            ],
            shortTitle: "요리 열기",
            systemImageName: "frying.pan"
        )
    }
}

/// 단축어 → 홈 화면으로 '이 요리를 열어 달라'는 요청을 넘기는 곳.
/// 앱이 막 켜지는 중이어도 값이 남아 있다가 홈 화면이 뜨는 순간 처리된다.
@MainActor
final class RecipeRouter: ObservableObject {
    static let shared = RecipeRouter()
    @Published var pendingRecipeID: String?
    /// Pro 가 아닌 사람이 단축어로 요리를 열었다 — 조리 화면이 뜬 뒤 그 위에 Pro 안내를 낸다 (→ CookView)
    @Published var siriPaywall = false
    /// 저녁 메뉴 알림 · 아이폰 검색(무료)으로 연 요리 — Siri 안내를 붙이지 않는다.
    var opensFree = false
}

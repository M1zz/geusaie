import SwiftUI
import TipKit
import LeeoKit

// 그사이에 — 한 요리 안에서 동시에 돌아가는 작업들.
// 면 삶는 그사이에 소스도 함께 끝낸다. 핵심은 '병렬'을 시간축에 보여주는 것.

@main
struct GeusaieApp: App {
    @Environment(\.scenePhase) private var scenePhase
    /// 할인 배너에서 연 페이월
    @State private var showsSalePaywall = false

    init() {
        // LeeoKit 계약을 켜는 한 줄 (→ GeusaieSpec.swift). 실행 횟수 기록 · 익명 사용 통계 ·
        // 크래시 진단 · 원격 킬스위치(→ GeusaieFlags.swift) · DEBUG 프리플라이트.
        // 통계·진단·플래그는 FeedbackHub(CloudKit)를 쓴다 — 그 iCloud 컨테이너 권한은 Geusaie.entitlements 에 있다.
        LeeoKit.bootstrap(GeusaieSpec.self, flags: GeusaieFlag.self)

        // 사용 팁 (→ GeusaieTips.swift). 스크린샷용 데모 실행에서는 팁이 화면을 가리지 않게 숨긴다.
        #if DEBUG
        if UserDefaults.standard.string(forKey: "demoRecipe") != nil {
            Tips.hideAllTipsForTesting()
        }
        #endif
        try? Tips.configure([.displayFrequency(.immediate)])

        // Apple Watch 와 알림의 [다음 단계] (→ CookRemote.swift). 앱이 알림 버튼으로 깨어나도 받게 시작하자마자 단다.
        CookRemote.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            RecipeListView()
                // 요리를 몇 번 끝낸 뒤에만, 버전당 한 번 "즐겁게 쓰고 계신가요?"를 묻는다.
                // 만족 → 시스템 리뷰 요청 / 아쉬움 → 피드백 화면
                .leeoSatisfactionCheck(GeusaieSpec.self)
                // 개발자가 보낸 의견에 답장하면, 앱이 앞으로 올 때 답장을 시트로 보여 준다 (LeeoKit).
                .leeoFeedbackReplyNotice(GeusaieSpec.self)
                // 그사이에 Pro — 산 것을 다시 읽는다. 팁 상품 · 끝나지 않은 팁도 LeeoStore 가 함께 챙긴다 (→ GeusaiePro.swift)
                .task { await Purchases.shared.refresh() }
                .task(priority: .utility) { RecipeSpotlight.index() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { Task { await Purchases.shared.refresh() } }
                    // 저녁 메뉴 알림을 지금 열 수 있는 요리로 다시 채운다.
                    if phase == .background { ComebackReminder.refresh() }
                }
                // 유료가 되면 축하, 모든 사용자가 한 번은 감사 인사를 받는다 (LeeoKit). 판정은 LeeoStore 가 한다.
                .modifier(Celebrations())
                // 할인 기간이면 앱을 연 뒤 한 번 할인 배너를 띄운다. 단추는 요금제를 연다 (LeeoKit).
                .leeoSaleBanner { showsSalePaywall = true }
                .sheet(isPresented: $showsSalePaywall) { PaywallView(reason: "sale_banner") }
                // 아이폰 듀오: 접힘을 재서 아래로 흘린다. 시트 · 알림창도 접힌 선을 비킨다 (LeeoKit Fold).
                .foldAware()
                // 숫자는 0-9 로 (아랍어에서 ١٢٣ 과 섞이지 않게 → Locale.app)
                .environment(\.locale, .app)
                // 친구가 보낸 레시피 링크 — 앱이 깔려 있으면 앱 클립 대신 여기로 온다. 앱 클립에서 만들다 앱을 깔았으면 처음 열 때 꺼낸다.
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let invite = ClipInvite(url: activity.webpageURL) { open(invite) }
                }
                .task { if let invite = ClipInvite.takeFromClip() { open(invite) } }
        }
    }

    /// 단축어 · 검색과 같은 길로 그 요리의 조리 화면을 연다 (→ RecipeRouter). 링크로 연 요리는 무료 레시피다.
    private func open(_ invite: ClipInvite) {
        RecipeRouter.shared.opensFree = true
        RecipeRouter.shared.pendingRecipeID = invite.recipeID
    }
}

/// 축하 · 감사 카드. 스크린샷용 데모 실행에서는 카드가 화면을 가리지 않게 달지 않는다.
private struct Celebrations: ViewModifier {
    func body(content: Content) -> some View {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "demoRecipe") != nil {
            content
        } else {
            content.leeoCelebrations(appName: GeusaieSpec.appName)
        }
        #else
        content.leeoCelebrations(appName: GeusaieSpec.appName)
        #endif
    }
}

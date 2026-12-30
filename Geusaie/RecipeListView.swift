import SwiftUI
import UIKit
import LeeoKit
import CoreSpotlight

// MARK: - 홈: 무엇을 만들지 고른다 → 병렬 타임라인이 펼쳐진다

struct RecipeListView: View {
    @StateObject private var session = CookSession.home
    @ObservedObject private var router = RecipeRouter.shared
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @State private var showOnboarding = false
    @State private var showSettings = false
    @Environment(\.foldLayout) private var fold
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    /// 펼친 아이폰 듀오에서 결과 쪽에 시작 전 화면을 보여 주는 요리. 처음엔 맨 위 요리.
    @State private var previewed = RecipeDB.all.first
    @State private var purchases = Purchases.shared
    /// 잠긴 팩 요리를 눌렀다 — 그 요리의 순서표와 함께 페이월을 낸다
    @State private var lockedRecipe: Recipe?
    /// 구독 6개월째 · 갱신 7일 전의 '구독 졸업' 제안
    @State private var showsGraduation = false
    /// 제목 옆 아이콘 그림 — 제목 글자와 함께 커진다
    @ScaledMetric(relativeTo: .largeTitle) private var markHeight: CGFloat = 30

    /// 아이패드를 넓게 쓸 때 — 왼쪽은 요리 목록, 오른쪽은 고른 요리의 시작 전 화면.
    /// Split View 로 좁아지면(가로 compact) 아이폰처럼 목록만.
    private var sideBySide: Bool { hSize == .regular && vSize == .regular }

    var body: some View {
        NavigationStack {
            Group {
                if sideBySide && !fold.isUnfolded {
                    HStack(spacing: 0) {
                        recipeList(selecting: true)
                            .frame(width: 400)
                        Divider().overlay(Theme.cardBorder)
                        previewPane
                    }
                } else {
                    // 아이폰 듀오를 펴면 고르는 쪽은 요리 목록, 결과 쪽은 고른 요리의 시작 전 화면(타임라인 · 순서).
                    // 접혀 있거나 보통 아이폰이면 목록만, 곧 지금 화면 그대로다.
                    FoldSplitView {
                        recipeList(selecting: fold.isUnfolded)
                    } result: {
                        previewPane
                    }
                }
            }
            // 피사계 심도 — 설정 · Pro 안내가 뜬 동안 요리 목록이 뒤로 물러난다
            .leeoDepth(showSettings || lockedRecipe != nil || showsGraduation)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                            .foregroundStyle(Theme.inkSoft)
                    }
                    .accessibilityLabel("설정")
                }
            }
            .onAppear {
                // 워치 · 알림의 [다음 단계]가 이 세션을 넘긴다
                session.mirrorsToWatch = true
                CookRemote.shared.session = session
                // 뷰가 그려지는 도중에 상태를 바꾸지 않도록 한 틱 뒤에
                DispatchQueue.main.async {
                    startDemoIfRequested()
                    if !hasSeenOnboarding && !Self.isDemoRun && session.recipe == nil {
                        showOnboarding = true
                    }
                }
            }
            // 단축어·Siri 로 고른 요리 — 앱이 막 켜지는 중이었어도 여기서 받는다
            .onReceive(router.$pendingRecipeID) { id in
                guard let id else { return }
                Task { await openFromShortcut(id) }
            }
            // 아이폰 검색에서 고른 요리 (→ RecipeSpotlight.swift)
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                guard let id = RecipeSpotlight.recipeID(from: activity) else { return }
                router.opensFree = true
                router.pendingRecipeID = id
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(item: $lockedRecipe) { PaywallView(highlight: .packs, preview: $0) }
            .sheet(isPresented: $showsGraduation) {
                LeeoGraduationOfferView(graduate: purchases.product(GeusaieProducts.graduateID)) {
                    await purchases.refresh()
                }
            }
            .onChange(of: purchases.graduationIsDue, initial: true) { _, due in
                guard due, !showsGraduation, lockedRecipe == nil, !showSettings, !showOnboarding,
                      session.recipe == nil else { return }
                purchases.markGraduationOffered()
                showsGraduation = true
            }
            .fullScreenCover(isPresented: $showOnboarding) { GeusaieOnboardingView().foldConfined() }
        }
        .tint(Theme.terracotta)
        .fullScreenCover(isPresented: Binding(
            get: { session.recipe != nil },
            set: { if !$0 { session.reset() } }
        )) {
            CookView(session: session)
        }
    }

    /// 요리 목록. selecting 이면 카드를 눌러 옆 화면에 고르고, 아니면 바로 조리 화면을 연다.
    private func recipeList(selecting: Bool) -> some View {
        ZStack {
            Theme.cream.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    ForEach(RecipeDB.free) { recipe in
                        card(recipe, selecting: selecting)
                    }
                    // 레시피 팩 — 처음 보는 사람에게도 보인다. 잠겨 있으면 누를 때 그 요리의 순서표와 함께 Pro 안내
                    ForEach(RecipeDB.packs) { pack in
                        packHeader(pack)
                        ForEach(pack.recipes) { recipe in
                            card(recipe, selecting: selecting)
                        }
                    }
                }
                .padding(16)
                // 아이패드에서 카드가 화면 끝까지 늘어나지 않게
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func card(_ recipe: Recipe, selecting: Bool) -> some View {
        let locked = !purchases.allows(recipe)
        return RecipeCard(recipe: recipe, isSelected: selecting && recipe == previewed, locked: locked) {
            if locked {
                lockedRecipe = recipe
            } else if selecting {
                // 옆에 시작 전 화면이 있으면 거기 띄운다. 시작은 거기 버튼으로.
                previewed = recipe
            } else {
                session.prepare(recipe)   // 시작은 조리 화면의 버튼으로
                OpenRecipeIntent.donate(recipe.id)
            }
        }
    }

    private func packHeader(_ pack: RecipePack) -> some View {
        Text(String(localized: "\(pack.name) 팩"))
            .font(.title3.weight(.heavy))
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 8)
    }

    @ViewBuilder private var previewPane: some View {
        if let previewed {
            RecipePreviewPane(recipe: previewed) {
                session.prepare(previewed)
                session.begin()
                OpenRecipeIntent.donate(previewed.id)
            }
        }
    }

    /// 단축어로 요리를 연다. 이미 요리 중이면 그 진행을 지우지 않는다 — 냄비가 돌고 있을 수 있다.
    ///
    /// Siri · 단축어는 Pro 다. Pro 가 아니어도 무료 요리는 그대로 열고, 연 다음에 안내한다(→ CookView).
    /// 팩 요리는 열지 않고 그 요리의 순서표와 함께 안내한다.
    private func openFromShortcut(_ id: String) async {
        router.pendingRecipeID = nil
        // 무료인 저녁 메뉴 알림 · 아이폰 검색으로 열었으면 Siri(Pro) 안내를 붙이지 않는다.
        let free = router.opensFree
        router.opensFree = false
        guard session.recipe == nil,
              let recipe = RecipeDB.all.first(where: { $0.id == id }) else { return }
        // 업데이트 직후 처음 켠 먼저 쓰던 사람이 안내를 보지 않게, 영수증을 먼저 읽는다
        await purchases.refreshEntitlements()
        // 첫 실행 안내·설정이 떠 있으면 먼저 내린다 (안내는 다음 실행에 다시 보인다).
        // 내려가는 중에 조리 화면을 올리면 무시되므로 내려간 뒤에 연다.
        let covering = showOnboarding || showSettings
        showOnboarding = false
        showSettings = false
        if covering { try? await Task.sleep(for: .seconds(0.6)) }
        guard purchases.allows(recipe) else {
            lockedRecipe = recipe
            return
        }
        session.prepare(recipe)
        guard !purchases.allows(.siri), !free else { return }
        // 조리 화면이 다 올라온 뒤에 그 위로 안내를 낸다 (올라오는 중에 내면 무시된다)
        try? await Task.sleep(for: .seconds(0.8))
        if session.recipe == recipe { router.siriPaywall = true }
    }

    /// 스크린샷용 데모 실행인가 — 이때는 첫 실행 안내로 화면을 가리지 않는다
    private static var isDemoRun: Bool {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "demoRecipe") != nil
        #else
        return false
        #endif
    }

    /// 스크린샷·디버그용: -demoRecipe <id> [-demoAt <초>] [-demoTextScale 0~3] · -demoPaywall 1 (잠긴 팩 요리의 페이월)
    /// (글자 크기 인자 이름을 앱 설정 키와 다르게 둔다 — 같으면 실행 인자 전체가 무시된다)
    private func startDemoIfRequested() {
        #if DEBUG
        let args = UserDefaults.standard
        if args.object(forKey: "demoTextScale") != nil {
            args.set(args.integer(forKey: "demoTextScale"), forKey: "textScale")
        }
        if args.bool(forKey: "demoLandscape") { Self.rotateToLandscape() }
        if args.bool(forKey: "demoPaywall") { lockedRecipe = RecipeDB.packs.first?.recipes.first }
        guard session.recipe == nil,
              let id = args.string(forKey: "demoRecipe"),
              let recipe = RecipeDB.all.first(where: { $0.id == id }) else { return }
        let at = args.integer(forKey: "demoAt")
        if at > 0 { session.start(recipe, at: at) } else { session.prepare(recipe) }
        #endif
    }

    #if DEBUG
    /// 스크린샷용 가로 전환 — 시뮬레이터를 손으로 돌릴 수 없을 때.
    /// 화면(scene)이 붙기 전에는 요청이 무시되므로 될 때까지 몇 번 다시 시도한다.
    private static func rotateToLandscape(_ tries: Int = 0) {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive } ??
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        scene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
        guard tries < 8 else { return }
        if scene?.interfaceOrientation.isLandscape != true {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { rotateToLandscape(tries + 1) }
        }
    }
    #endif

    private var header: some View {
        HStack(spacing: 10) {
            BrandMark().frame(height: markHeight)
        }
        .padding(.bottom, 4)
    }

}

// MARK: - 레시피 카드 — 고를 때 필요한 것만
//
// 고르는 순간에 알아야 하는 건 두 가지다. 얼마나 걸리나, 냄비가 몇 개 필요한가.
// 어떤 작업이 언제 오는지는 들어가면 다 나온다.

struct RecipeCard: View {
    let recipe: Recipe
    /// 펼친 아이폰 듀오에서 결과 쪽에 보이는 요리인가.
    var isSelected = false
    /// Pro 에서 열리는 팩 요리인가. 눌러도 시작하지 않고 Pro 안내가 뜬다.
    var locked = false
    let onStart: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button(action: onStart) {
            VStack(spacing: 0) {
                if let photo = recipe.photo {
                    RecipePhoto(name: photo).frame(height: 132)
                }
                HStack(spacing: 14) {
                    if recipe.photo == nil {
                        Text(recipe.emoji).font(.system(size: 40))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(recipe.name)
                            .font(.title3.weight(.heavy))
                            .foregroundStyle(Theme.ink)
                        // 고를 때는 분 단위면 충분하다
                        Text(recipe.summary)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.inkSoft)
                    }

                    Spacer(minLength: 8)
                    Image(systemName: locked ? "lock.circle.fill" : "play.circle.fill")
                        .font(.title)
                        .foregroundStyle(locked ? Theme.inkSoft : Theme.terracotta)
                }
                .padding(18)
            }
            .background(Theme.card)
            .clipShape(shape)
            .overlay(
                shape.stroke(isSelected ? Theme.terracotta : Theme.cardBorder,
                             lineWidth: isSelected ? 2.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        // 이모지·재생 아이콘을 따로 읽지 않고 한 문장으로
        .accessibilityLabel(String(localized: "\(recipe.name), 약 \(Int((Double(recipe.estimatedSeconds) / 60).rounded()))분, 냄비 \(recipe.potCount)개", locale: .app))
        .accessibilityHint(locked ? String(localized: "잠김. 그사이에 Pro에서 열려요") : String(localized: "조리 화면을 엽니다"))
        // 음성 명령은 요리 이름만 말해도 열리게
        .accessibilityInputLabels([Text(recipe.name)])
    }
}

// MARK: - 아이폰 듀오 결과 쪽 — 고른 요리의 시작 전 화면
//
// 조리 화면의 '시작 전'과 같은 것(타임라인 · 순서)을 목록 옆에 둔다. 고르는 동안 무엇이 언제 오는지 보고,
// 요리 시작을 누르면 조리 화면이 바로 돌기 시작한다. 시계는 시작 전이라 돌지 않는다.

struct RecipePreviewPane: View {
    let recipe: Recipe
    let onStart: () -> Void
    /// 시작 전 계획만 그리는 세션. 시작하지 않으므로 시계도 알림도 돌지 않는다.
    @StateObject private var preview = CookSession()

    var body: some View {
        ZStack {
            Theme.cream.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let photo = recipe.photo {
                        RecipePhoto(name: photo)
                            .frame(height: 180)
                            .overlay(alignment: .bottom) { RecipePhoto.shade }
                            .overlay(alignment: .bottomLeading) {
                                Text(recipe.name)
                                    .font(.title2.weight(.heavy))
                                    .foregroundStyle(.white)
                                    .padding(16)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    } else {
                        Text("\(recipe.emoji) \(recipe.name)")
                            .font(.title2.weight(.heavy))
                            .foregroundStyle(Theme.ink)
                            .accessibilityAddTraits(.isHeader)
                    }
                    if preview.recipe == recipe {
                        GanttTimeline(recipe: recipe, session: preview)
                        StepChecklist(recipe: recipe, session: preview)
                    }
                }
                .padding(16)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: onStart) {
                Label("요리 시작", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(FilledButton(tint: Theme.terracotta))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Theme.cream)
        }
        .onChange(of: recipe, initial: true) { _, recipe in preview.prepare(recipe) }
    }
}

// MARK: - 요리 사진
//
// 다 된 접시를 먼저 보여 준다 — 고르는 순간 '이걸 만들고 싶다'가 생기게.
// 사진은 꾸밈이라 읽지 않는다. 출처는 docs/engineering/photo-credits.md.

extension Recipe {
    /// 다 된 접시 사진(에셋 이름). 사진이 없는 요리는 nil — 이모지로 그린다.
    var photo: String? {
        switch id {
        case "aglio-olio":     "RecipeAglioOlio"
        case "tomato-cream":   "RecipeTomatoCream"
        case "kimchi-stew":    "RecipeKimchiStew"
        case "doenjang-stew":  "RecipeDoenjangStew"
        default:               nil
        }
    }
}

/// 주어진 틀을 가득 채우는 사진. 높이는 쓰는 쪽이 정한다.
struct RecipePhoto: View {
    let name: String

    var body: some View {
        Color.clear
            .overlay { Image(name).resizable().scaledToFill() }
            .clipped()
            .accessibilityHidden(true)
    }

    /// 사진 위 흰 글자가 밝은 접시 위에서도 읽히게 아래쪽을 어둡게
    static var shade: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0.35),
                               .init(color: .black.opacity(0.45), location: 0.65),
                               .init(color: .black.opacity(0.8), location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
}

import SwiftUI
import LeeoKit

// MARK: - 첫 실행 안내
//
// 이 앱은 '타이머 여러 개'가 아니라 '냄비 두 개가 겹쳐 도는 시간표'다.
// 처음 보면 색과 막대가 무엇을 뜻하는지 모르고 지나가기 쉬워서, 세 장만 보여 준다.
// 한 번 보면 다시 뜨지 않고, 설정의 '사용 방법 다시 보기'로 언제든 다시 열 수 있다.

struct GeusaieOnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @State private var page = 0

    private struct Page: Identifiable {
        let id: Int
        /// nil 이면 앱 아이콘의 두 링
        let symbol: String?
        let tint: Color
        /// 위에 까는 사진(에셋 이름)
        let photo: String
        let title: LocalizedStringKey
        let body: LocalizedStringKey
    }

    private let pages: [Page] = [
        Page(id: 0, symbol: nil, tint: Theme.terracotta, photo: "OnboardingPot",
             title: "냄비 두 개를 한 화면에",
             body: "면 삶는 그사이에 소스까지. 냄비마다 무엇을 하는 중인지, 얼마나 남았는지 따로 보여 드려요."),
        Page(id: 1, symbol: "exclamationmark.triangle.fill", tint: Theme.terracotta, photo: "OnboardingPan",
             title: "색이 곧 급한 정도",
             body: "빨강은 미루면 면이 퍼지거나 타는 일이에요. 초록은 도마 일이라 손이 빌 때 천천히 하면 돼요."),
        Page(id: 2, symbol: "mic.fill", tint: Theme.green, photo: "RecipeTomatoCream",
             title: "다 했으면 \"다음\"",
             body: "버튼을 누르거나, 손이 젖었으면 \"다음\"이라고 말하세요. 냄비가 다 되면 알림으로 알려 드려요."),
    ]

    private var isLast: Bool { page == pages.count - 1 }

    var body: some View {
        ZStack {
            Theme.cream.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    if !isLast {
                        Button("건너뛰기") { finish(skipped: true) }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.inkSoft)
                    }
                }
                .frame(height: 44)
                .padding(.horizontal, 20)

                TabView(selection: $page) {
                    ForEach(pages) { p in
                        pageView(p).tag(p.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))

                Button {
                    if isLast { finish(skipped: false) } else { withAnimation { page += 1 } }
                } label: {
                    Text(isLast ? "시작하기" : "다음")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(FilledButton(tint: Theme.terracotta))
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
            .frame(maxWidth: 560)
        }
    }

    private func pageView(_ p: Page) -> some View {
        VStack(spacing: 20) {
            Spacer(minLength: 0)
            // 사진 아래 끝에 아이콘을 반쯤 걸친다. 글자가 커지면 사진이 먼저 줄어든다.
            RecipePhoto(name: p.photo)
                .frame(minHeight: 90, maxHeight: 230)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .padding(.bottom, 50)
                .overlay(alignment: .bottom) { badge(p) }
                .padding(.horizontal, -12)
            pageText(p)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 40)
        .accessibilityElement(children: .combine)
    }

    private func badge(_ p: Page) -> some View {
        Group {
            if let symbol = p.symbol {
                Image(systemName: symbol)
                    .font(.system(size: 46, weight: .bold))
                    .foregroundStyle(p.tint)
            } else {
                BrandMark(gap: Theme.card).frame(width: 64)
            }
        }
        .frame(width: 100, height: 100)
        .background(Circle().fill(Theme.card))
        .overlay(Circle().stroke(Theme.cream, lineWidth: 4))
        .accessibilityHidden(true)
    }

    @ViewBuilder private func pageText(_ p: Page) -> some View {
        Text(p.title)
            .font(.title2.weight(.heavy))
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(.center)
        Text(p.body)
            .font(.body)
            .foregroundStyle(Theme.inkSoft)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func finish(skipped: Bool) {
        // 설정에서 다시 본 안내는 세지 않는다 — 첫 안내만 한 번.
        if !hasSeenOnboarding {
            LeeoAnalyticsCenter.track(.custom(name: skipped ? "onboarding_skipped" : "onboarding_completed", parameters: [:]))
        }
        hasSeenOnboarding = true
        dismiss()
    }
}

import SwiftUI
import StoreKit
import LeeoKit

// MARK: - 설정 — 그사이에 Pro · 지원
//
// 이 앱의 설정은 조리 화면 안에 있다(글자 크기·마이크). 여기는 그사이에 Pro(구독 관리 · 평생으로 바꾸기 · 복원)와
// 앱 밖으로 나가는 길을 모은다: 의견 보내기 · 리뷰 · 정책 링크, 그리고 첫 실행 안내 다시 보기.

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showOnboarding = false
    @State private var purchases = Purchases.shared
    @State private var showsPaywall = false
    @State private var showsGraduation = false
    @State private var showsManageSubscription = false

    var body: some View {
        NavigationStack {
            List {
                proSection

                // 저녁 준비할 때쯤 오늘 요리 하나 — 무료 (→ ComebackReminder.swift)
                Section {
                    ComebackReminderRows(title: "저녁 메뉴 알림")
                }

                Section("지원") {
                    LeeoSupportSection<GeusaieSpec>()
                    // 앞으로 만들 기능 — 원본은 GeusaieRoadmap.swift
                    NavigationLink(LeeoRoadmapText.entry) { RoadmapScreen() }
                    // 친구에게 소개하기 — App Store ID 가 없으면 그리지 않는다
                    LeeoShareAppLink<GeusaieSpec>()
                }

                Section("도움말") {
                    Button { showOnboarding = true } label: {
                        Label("사용 방법 다시 보기", systemImage: "questionmark.circle")
                    }
                }
            }
            // 피사계 심도 — Pro 안내가 뜬 동안 설정 목록이 뒤로 물러난다
            .leeoDepth(showsPaywall || showsGraduation)
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    // 세로로 서는 툴바(아이폰 듀오)에서는 아이콘 없는 아이템이 사라진다.
                    Button { dismiss() } label: { Label("닫기", systemImage: "xmark") }
                }
            }
            .fullScreenCover(isPresented: $showOnboarding) {
                GeusaieOnboardingView().foldConfined()
            }
            .manageSubscriptionsSheet(isPresented: $showsManageSubscription)
            .sheet(isPresented: $showsPaywall) { PaywallView() }
            .sheet(isPresented: $showsGraduation) {
                LeeoGraduationOfferView(graduate: purchases.product(GeusaieProducts.graduateID)) {
                    await purchases.refresh()
                }
            }
            .task { await purchases.refresh() }
        }
        .tint(Theme.terracotta)
    }

    // MARK: - 요금제와 응원

    /// 요금제 · 응원 · 선물을 설정 맨 위 한 칸에. 복원은 칸 끝에 둔다.
    private var proSection: some View {
        Section {
            if purchases.isPro {
                // 산 사람은 눌러서 내 회원 카드로 들어간다
                LeeoPlanLink<GeusaieSpec>(.geusaiePro) {
                    Label {
                        Text("그사이에 Pro 사용 중")
                    } icon: {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.green)
                    }
                } plans: {
                    PaywallView()
                }
            } else {
                Button {
                    showsPaywall = true
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("그사이에 Pro")
                            .font(.body.weight(.semibold))
                        Text("레시피 팩, Siri · 단축어로 바로 열기")
                            .foregroundStyle(Theme.inkSoft)
                    }
                }
            }
            // 구독 중인 사람에게는 늘 평생으로 바꾸는 길이 있다.
            if purchases.subscription != nil {
                Button(LeeoLadderText.manageSubscription) { showsManageSubscription = true }
                if purchases.product(GeusaieProducts.graduateID) != nil, !purchases.ownsLifetime {
                    Button(LeeoLadderText.switchToLifetimeEntry) { showsGraduation = true }
                }
            }
            // 개발자 응원하기 - 판매 중인 팁이 있어야 선다. 아무것도 열지 않는다 (→ GeusaieTipJar.swift)
            LeeoTipJarLink<GeusaieSpec>(tipJar: purchases.tipJar)
            if let first = purchases.store.gifts.first, let last = purchases.store.gifts.last {
                GiftLink(first: first, last: last, gifts: purchases.store.gifts)
            }
            Button("구매 복원") {
                Task { await purchases.restore() }
            }
            .disabled(purchases.isWorking)
        } header: {
            Text(LeeoTipText.planSection)
        } footer: {
            if let message = purchases.failureMessage {
                Text(message)
            }
        }
    }
}

// MARK: - 선물하기

/// 설정 ▸ Pro 선물하기. 들어가면 기간(1개월 · 1년)을 고르고 선물하는 한 화면이다(LeeoKit `LeeoGiftPickerView`).
/// ⚠️ 상품이 App Store 에서 와야 줄이 선다(`isAvailable`). 이미 보냈거나 결제만 되고 코드를 못 받은 선물이 있으면 늘 선다.
/// ⚠️ 선물 엔진은 따로 지켜본다 — 상품은 앱이 뜬 뒤에 온다. 적힌 순서대로 불러오므로 마지막이 오면 다 온 것이다.
/// ⚠️ 문구는 모두 LeeoKit 카탈로그(`LeeoGiftText`)에 있다.
private struct GiftLink: View {
    @ObservedObject var first: LeeoGiftStore
    @ObservedObject var last: LeeoGiftStore
    let gifts: [LeeoGiftStore]
    @State private var showSupport = false

    private var senders: [LeeoGiftStore] {
        gifts.filter { $0.isAvailable || $0.pendingCount > 0 || !$0.sentGifts.isEmpty }
    }

    var body: some View {
        let senders = self.senders
        if !senders.isEmpty {
            NavigationLink {
                LeeoGiftPickerView<GeusaieSpec>(gifts: senders, showsRedeemLink: false,
                                                onContactSupport: { showSupport = true })
                    .sheet(isPresented: $showSupport) {
                        NavigationStack {
                            LeeoFeedbackView<GeusaieSpec>(initialType: .bug,
                                                          extraInfo: gifts.flatMap(\.supportLines),
                                                          initialCategory: .purchase)
                        }
                    }
            } label: {
                Label(LeeoGiftText.sendEntry, systemImage: "gift")
            }
        }
    }
}

//
//  GeusaieSpec.swift
//  Geusaie
//
//  LeeoKit 계약(LeeoAppSpec) 준수 — 이 앱의 공통 기능 설정값 단일 소스.
//  피드백·리뷰·진단 구현은 전부 LeeoKit 에 있고, 앱은 이 설정만 제공한다.
//
//  ⚠️ recordType/상품 ID는 CloudKit Dashboard·기존 사용자 기기와의 계약이다 — 변경 금지.
//

import Foundation
import LeeoKit

enum GeusaieSpec: LeeoAppSpec {
    static let appName = "그사이에"
    static let developerEmail = "leeo@kakao.com"

    /// 공용 피드백 허브(FeedbackHub)로 수집 — appIdentifier(번들 ID)로 앱을 구분한다.
    /// 컨테이너 권한은 Geusaie.entitlements 에 있다 — 빼면 CKContainer 를 만드는 순간 앱이 죽는다.
    static let feedback = LeeoFeedbackConfig(
        containerIdentifier: "iCloud.com.Ysoup.FeedbackHub",
        appIdentifier: "com.leeo.geusaie"
    )

    /// 개인정보·지원 페이지 (LeeoKit 3.x 부터 필수). README.md 에 적힌 주소를 그대로 쓴다.
    static let legal = LeeoLegalConfig(
        privacyURL: URL(string: "https://m1zz.github.io/geusaie/privacy.html")!,
        supportURL: URL(string: "https://m1zz.github.io/geusaie/support.html")!,
        marketingURL: URL(string: "https://m1zz.github.io/geusaie/")!
    )

    /// App Store 숫자 ID — 설정의 친구에게 소개하기·리뷰 남기기 링크가 쓴다.
    static let appStoreID: String? = "6793473149"

    /// 수익모델 — 무료 다운로드 + 무료 · Pro. Pro 는 주 · 월 · 연 구독과 평생.
    /// 무엇이 Pro 인지는 `GeusaieFeature`, 상품은 `GeusaieProducts` 에 있다 (→ GeusaiePro.swift).
    static let monetization = LeeoMonetization.freemiumSubscription(
        LeeoSubscriptionConfig(
            productIDs: GeusaieProducts.productIDs,
            // 자체 약관이 없으므로 애플 표준 사용권 계약(EULA)을 건다. 구독을 파는 앱의 심사 필수 항목이다.
            termsURL: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!,
            gate: LeeoGatePolicy(proOnly: Set(GeusaieFeature.allCases.map(\.rawValue))),
            // 개발자 응원하기(팁) — 소모성 셋. 기능을 열지 않는다.
            // 선물하기 — Pro 1개월 · 1년 구독 선물. 보내는 사람이 소모성 선물 상품을 사면 허브 공개 DB 의
            // 오퍼 코드 묶음에서 한 장을 App Store 사용 링크로 보낸다. 여는 것은 App Store 다(지침 3.1.1).
            moreGifts: [
                (GeusaieProducts.giftMonthlyID, GeusaieProducts.monthlyID, LeeoGiftTerm.month),
                (GeusaieProducts.giftYearlyID, GeusaieProducts.yearlyID, .year),
            ].map { gift, grants, term in
                LeeoGiftConfig(productID: gift, grantsProductID: grants,
                               containerIdentifier: "iCloud.com.Ysoup.FeedbackHub",
                               sellsGifts: true, term: term)
            },
            tipJar: LeeoTipJarConfig(productIDs: GeusaieProducts.tipProductIDs)))

    /// 익명 사용 통계 → FeedbackHub(CloudKit). 기본값(Noop)이면 부트스트랩이 아무것도 보내지 않는다.
    static let analytics: any LeeoAnalytics = LeeoUsageAnalytics(spec: GeusaieSpec.self)
}

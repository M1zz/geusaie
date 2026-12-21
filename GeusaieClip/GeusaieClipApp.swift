//
//  GeusaieClipApp.swift
//  GeusaieClip
//
//  친구가 보낸 레시피 링크를 누르면 앱 없이 열린다. 할 일을 하나씩 보여 주고, 냄비가 혼자 도는 시간은 타이머로 재며
//  그사이에 다음 일을 이어 간다 — 앱의 맛보기다. 받은 레시피는 담아 두었다가 앱을 받으면 바로 열린다 (→ ClipInvite.swift).
//

import AudioToolbox
import StoreKit
import SwiftUI

@main
struct GeusaieClipApp: App {
    @State private var invite: ClipInvite?

    var body: some Scene {
        WindowGroup {
            Group {
                if let recipe = invite?.recipe ?? RecipeDB.free.first {
                    ClipCookView(recipe: recipe).id(recipe.id)
                }
            }
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { open($0.webpageURL) }
            .onOpenURL { open($0) }
            #if DEBUG
            // 시뮬레이터 확인용: simctl 로 띄우면 링크가 활동으로 오지 않아 환경 변수에서 읽는다.
            .task { if invite == nil { open(ProcessInfo.processInfo.environment["_XCAppClipURL"].flatMap(URL.init(string:))) } }
            #endif
            .tint(Theme.terracotta)
        }
    }

    private func open(_ url: URL?) {
        guard let found = ClipInvite(url: url) else { return }
        invite = found
        found.keepForApp()
    }
}

/// 한 번에 한 일. 냄비 일(cook)은 타이머를 켜고 바로 다음 일로 넘어간다 — 위의 타이머 줄이 대신 지켜본다.
struct ClipCookView: View {
    let recipe: Recipe
    private let steps: [RecipeStep]
    @State private var index = 0
    /// 돌고 있는 냄비 타이머: 일 id → 끝나는 때
    @State private var timers: [(step: RecipeStep, ends: Date)] = []
    @State private var rang: Set<String> = []
    @State private var showsStore = false

    init(recipe: Recipe) {
        self.recipe = recipe
        let plan = recipe.previewPlan
        steps = recipe.steps.sorted { (plan.start($0), plan.end($0)) < (plan.start($1), plan.end($1)) }
    }

    private var finished: Bool { index >= steps.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                TimelineView(.periodic(from: .now, by: 1)) { context in timerStrip(now: context.date) }
                if finished { doneCard } else { stepCard(steps[index]) }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.cream.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) { controls }
        .appStoreOverlay(isPresented: $showsStore) { SKOverlay.AppClipConfiguration(position: .bottom) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "\(recipe.emoji) \(recipe.name)").font(.title.bold())
            Text(verbatim: recipe.summary).foregroundStyle(Theme.inkSoft)
            ProgressView(value: Double(min(index, steps.count)), total: Double(steps.count))
                .padding(.top, 6)
        }
    }

    @ViewBuilder private func timerStrip(now: Date) -> some View {
        if !timers.isEmpty {
            VStack(spacing: 8) {
                ForEach(timers, id: \.step.id) { timer in
                    let left = Int(timer.ends.timeIntervalSince(now).rounded(.up))
                    HStack {
                        Text(verbatim: "\(timer.step.emoji) \(timer.step.name)")
                        Spacer()
                        Text(left > 0 ? formatSeconds(left) : String(localized: "다 됐어요"))
                            .font(.headline.monospacedDigit())
                    }
                    .padding(12)
                    .foregroundStyle(left > 0 ? Theme.ink : .white)
                    .background(left > 0 ? recipe.color(for: timer.step.lane).opacity(0.18) : Theme.terracotta,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onChange(of: left <= 0) { _, over in ring(timer.step, over: over) }
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private func stepCard(_ step: RecipeStep) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: step.lane).font(.subheadline.weight(.semibold))
                .foregroundStyle(recipe.inkColor(for: step.lane))
            Text(verbatim: "\(step.emoji) \(step.name)").font(.title2.bold())
            ForEach(step.detail, id: \.self) { line in
                Label { Text(verbatim: line) } icon: { Image(systemName: "circle.fill").font(.system(size: 6)) }
            }
            if let done = step.doneWhen {
                Label { Text(verbatim: done) } icon: { Image(systemName: "eye") }.foregroundStyle(Theme.inkSoft)
            }
            if let tip = step.tip {
                Text(verbatim: tip).font(.callout).foregroundStyle(Theme.inkSoft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var doneCard: some View {
        Text("완성됐어요 🍴 접시에 담으세요")
            .font(.title2.bold())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var controls: some View {
        VStack(spacing: 10) {
            if !finished {
                let step = steps[index]
                Button { next(step) } label: {
                    Group {
                        if step.role == .cook {
                            Label { Text("타이머 \(formatSeconds(step.duration)) 켜고 다음") } icon: { Image(systemName: "timer") }
                        } else {
                            Label("다 했어요, 다음", systemImage: "arrow.right")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            Button { showsStore = true } label: {
                Label("전체 앱 받기", systemImage: "arrow.down.circle.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .fontWeight(.semibold)
        .frame(maxWidth: 560)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .background(Theme.cream.opacity(0.95).ignoresSafeArea())
    }

    private func next(_ step: RecipeStep) {
        if step.role == .cook { timers.append((step, Date.now.addingTimeInterval(TimeInterval(step.duration)))) }
        withAnimation { index += 1 }
    }

    /// 냄비 타이머가 끝나면 한 번 울리고 떨린다.
    private func ring(_ step: RecipeStep, over: Bool) {
        guard over, rang.insert(step.id).inserted else { return }
        AudioServicesPlayAlertSound(SystemSoundID(1005))
    }
}

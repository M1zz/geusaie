//
//  ClipInvite.swift
//  Geusaie · GeusaieClip
//
//  친구에게 레시피 보내기 — 링크 하나로 앱 없이 그 요리를 단계 타이머와 함께 따라 만든다.
//  링크는 Apple 이 앱 클립마다 주는 기본 주소다. 앱이 깔려 있으면 앱이, 없으면 앱 클립이 열린다.
//  링크에는 레시피 id 하나만 담는다 — 레시피는 앱 · 앱 클립 안에 이미 있다. 무료 레시피만 보낼 수 있다.
//

import Foundation

struct ClipInvite: Equatable, Identifiable {
    var recipeID: String

    var id: String { recipeID }
    var recipe: Recipe? { RecipeDB.free.first { $0.id == recipeID } }

    private static let base = "https://appclip.apple.com/id?p=com.leeo.geusaie.Clip"
    private static let group = "group.com.leeo.geusaie"
    private static let handoffKey = "clipInvite"

    /// 무료 레시피만 — 레시피 팩(Pro)은 링크로 열지 않는다.
    init?(recipe: Recipe) {
        guard RecipeDB.free.contains(where: { $0.id == recipe.id }) else { return nil }
        recipeID = recipe.id
    }

    init?(url: URL?) {
        guard let url, url.host == "appclip.apple.com",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let id = items.first(where: { $0.name == "r" })?.value, id.count <= 40,
              RecipeDB.free.contains(where: { $0.id == id }) else { return nil }
        recipeID = id
    }

    var url: URL {
        var parts = URLComponents(string: Self.base)!
        parts.queryItems = (parts.queryItems ?? []) + [URLQueryItem(name: "r", value: recipeID)]
        return parts.url!
    }

    // MARK: 앱 클립 → 앱

    /// 앱 클립이 담아 둔다 — 앱을 받아 처음 열면 그 요리가 바로 열린다.
    func keepForApp() {
        UserDefaults(suiteName: Self.group)?.set(url.absoluteString, forKey: Self.handoffKey)
    }

    /// 앱이 한 번 꺼내 간다.
    static func takeFromClip() -> ClipInvite? {
        guard let defaults = UserDefaults(suiteName: group), let text = defaults.string(forKey: handoffKey) else { return nil }
        defaults.removeObject(forKey: handoffKey)
        return ClipInvite(url: URL(string: text))
    }
}

import CoreSpotlight
import UniformTypeIdentifiers

/// 아이폰 검색에서 요리를 이름으로 찾는다 — 누르면 그 요리의 조리 화면을 연다 (→ RecipeRouter). 무료 기능이다.
enum RecipeSpotlight {
    private static let domain = "recipes"

    /// 레시피는 앱에 든 것이 전부라 켤 때마다 통째로 다시 올린다 (앱 언어가 바뀌어도 이름이 따라온다).
    static func index() {
        CSSearchableIndex.default().indexSearchableItems(items)
    }

    static var items: [CSSearchableItem] {
        RecipeDB.all.map { recipe in
            let a = CSSearchableItemAttributeSet(contentType: .content)
            a.title = recipe.name
            a.contentDescription = recipe.summary
            return CSSearchableItem(uniqueIdentifier: recipe.id, domainIdentifier: domain, attributeSet: a)
        }
    }

    /// 검색 결과를 눌러 들어왔을 때 어느 요리인가
    static func recipeID(from activity: NSUserActivity) -> String? {
        activity.userInfo?[CSSearchableItemActivityIdentifier] as? String
    }
}

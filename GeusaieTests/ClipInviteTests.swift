import XCTest
@testable import Geusaie

/// 친구에게 레시피 보내기 — 링크가 앱 클립까지 레시피를 그대로 싣고, 이상한 링크는 받지 않는다.
final class ClipInviteTests: XCTestCase {
    func testFreeRecipesRoundTrip() throws {
        for recipe in RecipeDB.free {
            let invite = try XCTUnwrap(ClipInvite(recipe: recipe))
            XCTAssertTrue(invite.url.absoluteString.hasPrefix("https://appclip.apple.com/id?p=com.leeo.geusaie.Clip&r="))
            XCTAssertEqual(ClipInvite(url: invite.url)?.recipe?.id, recipe.id)
        }
    }

    /// 레시피 팩(Pro) 요리는 링크로 보내지도, 받아 열지도 않는다.
    func testPackRecipesStayClosed() {
        for recipe in RecipeDB.packs.flatMap(\.recipes) {
            XCTAssertNil(ClipInvite(recipe: recipe))
            XCTAssertNil(ClipInvite(url: URL(string: "https://appclip.apple.com/id?p=com.leeo.geusaie.Clip&r=\(recipe.id)")))
        }
    }

    func testRejectsOddLinks() {
        let base = "https://appclip.apple.com/id?p=com.leeo.geusaie.Clip"
        XCTAssertNil(ClipInvite(url: nil))
        XCTAssertNil(ClipInvite(url: URL(string: base)))
        XCTAssertNil(ClipInvite(url: URL(string: base + "&r=no-such-dish")))
        XCTAssertNil(ClipInvite(url: URL(string: base + "&r=" + String(repeating: "a", count: 41))))
        XCTAssertNil(ClipInvite(url: URL(string: "https://example.com/id?p=com.leeo.geusaie.Clip&r=aglio-olio")))
    }
}

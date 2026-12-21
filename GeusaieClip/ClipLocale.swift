import Foundation

/// 앱은 LeeoKit 의 Locale.app(앱 언어, 숫자는 0-9)을 쓴다. 앱 클립은 LeeoKit 을 싣지 않으므로 기기 언어를 그대로 쓴다.
extension Locale {
    static var app: Locale { .current }
}

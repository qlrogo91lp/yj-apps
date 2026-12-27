import Foundation
@testable import Hanjan
import Testing

/// 이 버전은 한국어만 낸다. 테스트는 앱 안에서 돌므로 `Bundle.main` 이 한잔 앱이다.
struct AppLanguageTests {
    @Test func appIsKoreanOnly() {
        #expect(Bundle.main.developmentLocalization == "ko")
        #expect(Bundle.main.preferredLocalizations.first == "ko")
        #expect(!Bundle.main.localizations.contains("en"))
    }
}

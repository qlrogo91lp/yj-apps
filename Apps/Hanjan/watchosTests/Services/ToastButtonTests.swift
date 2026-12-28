@testable import Hanjan_Watch_App
import Testing

struct ToastButtonTests {
    @Test func title_showsRatioOnlyWhenOn() {
        #expect(ToastButtonTitle.text(every: nil) == "짠")
        #expect(ToastButtonTitle.text(every: 2) == "짠 2")
    }

    @Test func spokenValue_saysOnOrOff() {
        #expect(ToastButtonTitle.spokenValue(every: nil) == "꺼짐")
        #expect(ToastButtonTitle.spokenValue(every: 2) == "켜짐, 2번 중 1번")
    }
}

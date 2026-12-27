@testable import Hanjan_Watch_App
import Testing

struct ToastButtonTests {
    @Test func title_matchesPhone() {
        #expect(ToastButton.title(every: nil) == "짠 1")
        #expect(ToastButton.title(every: 2) == "짠 2")
        #expect(ToastButton.title(every: 3) == "짠 3")
    }

    @Test func spokenValue_saysOnOrOff() {
        #expect(ToastButton.spokenValue(every: nil) == "꺼짐")
        #expect(ToastButton.spokenValue(every: 2) == "켜짐, 2번 중 1번")
        #expect(ToastButton.spokenValue(every: 3) == "켜짐, 3번 중 1번")
    }
}

@testable import Hanjan
import Testing

struct EndConfirmCopyTests {
    @Test func title_saysThereIsNothingToKeepWhenEmpty() {
        #expect(EndConfirmCopy.title(isEmpty: true) == "마신 잔이 없어요")
        #expect(EndConfirmCopy.title(isEmpty: false) == "술자리를 종료할까요?")
        #expect(EndConfirmCopy.emptyMessage == "지금 종료하면 기록이 남지 않아요.")
    }
}

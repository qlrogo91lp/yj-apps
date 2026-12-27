/// 종료 확인 창의 문구. iPhone 과 워치가 같이 쓴다.
nonisolated enum EndConfirmCopy {
    static let emptyMessage = "지금 종료하면 기록이 남지 않아요."

    /// `isEmpty` 는 마신 잔이 0잔이라는 뜻이다. 짠만 누른 것은 세지 않는다.
    static func title(isEmpty: Bool) -> String {
        isEmpty ? "마신 잔이 없어요" : "술자리를 종료할까요?"
    }
}

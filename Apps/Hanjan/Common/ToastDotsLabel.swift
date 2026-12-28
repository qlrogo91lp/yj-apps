/// 짠 모드 동그라미의 VoiceOver 문구. 동그라미는 마시지 않고 짠만 한 횟수를 채운다.
nonisolated enum ToastDotsLabel {
    static func text(filled: Int, total: Int) -> String {
        filled == total ? "한 잔 마실 차례" : "짠만 \(total)번 중 \(filled)번"
    }
}

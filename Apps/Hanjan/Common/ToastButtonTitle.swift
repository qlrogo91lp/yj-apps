/// 짠 모드 버튼 글자. iPhone 홈과 워치 입력 화면이 같이 쓴다.
nonisolated enum ToastButtonTitle {
    static func text(every: Int?) -> String {
        every.map { "짠 \($0)" } ?? "짠"
    }
}

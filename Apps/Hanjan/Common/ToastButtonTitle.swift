/// 짠 모드 버튼 글자. iPhone 홈과 워치 입력 화면이 같이 쓴다.
nonisolated enum ToastButtonTitle {
    static func text(every: Int?) -> String {
        every.map { "짠 \($0)" } ?? "짠"
    }

    /// VoiceOver 값. 라벨은 "짠 모드"다.
    static func spokenValue(every: Int?) -> String {
        every.map { "켜짐, \($0)번 중 1번" } ?? "꺼짐"
    }
}

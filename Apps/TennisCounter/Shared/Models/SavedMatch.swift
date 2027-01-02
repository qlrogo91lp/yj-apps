import Foundation

/// 워치에 저장해 둔 자주 하는 경기. 이름은 따로 저장하지 않고 설정으로 짓는다.
struct SavedMatch: Identifiable, Equatable {
    /// 설정을 고쳐도 바뀌지 않는다. 워치의 동작 버튼처럼 화면 밖에서 이 경기를 가리키는 값이다.
    let id: UUID
    var options: MatchOptions
}

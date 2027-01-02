import Foundation

/// 테스트마다 비어 있는 저장소. 앱의 진짜 설정과 섞이지 않는다.
func makeEmptyDefaults() -> UserDefaults {
    let name = "RalliWatchTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

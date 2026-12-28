import Foundation

/// 앱이 좌표로 찾아 채운 장소 이름. 사용자가 적은 회고와 구별하려고 이 기기에만 남긴다. 최근 100개.
struct AutoPlaceNames {
    private let defaults: UserDefaults
    private let key = "autoPlaceNames"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var entries: [String] {
        defaults.stringArray(forKey: key) ?? []
    }

    func remember(_ name: String, for id: UUID) {
        defaults.set(Array((entries + [entry(name, id)]).suffix(100)), forKey: key)
    }

    /// 상태, 함께한 사람, 메모, 직접 적은 장소 이름 가운데 하나라도 있으면 true.
    func isReviewed(_ record: SessionRecord) -> Bool {
        if record.condition != nil || !(record.companions ?? []).isEmpty || record.memo?.isEmpty == false { return true }
        guard let place = record.placeName, !place.isEmpty else { return false }
        return !entries.contains(entry(place, record.id))
    }

    private func entry(_ name: String, _ id: UUID) -> String {
        "\(id.uuidString) \(name)"
    }
}

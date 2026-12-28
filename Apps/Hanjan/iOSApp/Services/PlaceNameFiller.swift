import Foundation
import SwiftData

/// 끝난 기록의 비어 있는 장소 이름을 좌표로 찾아 채운다. 같은 기록의 조회가 이미 돌고 있으면 그 결과를 함께 기다린다.
@MainActor final class PlaceNameFiller {
    typealias Lookup = (_ latitude: Double, _ longitude: Double) async -> String?

    static let shared = PlaceNameFiller()

    private let lookup: Lookup
    private let autoNames: AutoPlaceNames
    private var inFlight: [UUID: Task<String?, Never>] = [:]

    init(lookup: @escaping Lookup = PlaceNameLookup.name, defaults: UserDefaults = .standard) {
        self.lookup = lookup
        autoNames = AutoPlaceNames(defaults: defaults)
    }

    func name(for sessionId: UUID, latitude: Double, longitude: Double) async -> String? {
        if let running = inFlight[sessionId] { return await running.value }
        let task = Task { await lookup(latitude, longitude) }
        inFlight[sessionId] = task
        defer { inFlight[sessionId] = nil }
        return await task.value
    }

    /// 실패하면 그대로 둔다 — 다음에 앱을 열 때나 상세를 열 때 다시 시도한다.
    func fill(sessionId: UUID, in context: ModelContext) async {
        let store = RecordStore(context: context)
        guard let record = store.session(id: sessionId), record.endedAt != nil, record.placeName == nil,
              let latitude = record.latitude, let longitude = record.longitude else { return }
        let name = await name(for: sessionId, latitude: latitude, longitude: longitude)
        // 조회하는 사이 기록이 지워졌을 수 있다. 지워진 기록에 쓰면 앱이 죽으므로 다시 찾아서 있을 때만 남긴다.
        guard let current = store.session(id: sessionId) else { return }
        do {
            if try store.fillPlaceName(current, name: name), let filled = current.placeName { autoNames.remember(filled, for: current.id) }
        } catch { NSLog("한잔 장소 저장 실패: %@", String(describing: error)) }
    }

    /// 홈에 보이는 최근 기록만 다시 시도한다. 지도 서비스는 요청이 잦으면 거절하므로 하나씩 조회한다.
    func fillRecent(in context: ModelContext, limit: Int = 3) async {
        var descriptor = FetchDescriptor<SessionRecord>(predicate: #Predicate { $0.endedAt != nil },
                                                        sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = limit
        let ids = ((try? context.fetch(descriptor)) ?? []).map(\.id)
        for id in ids {
            await fill(sessionId: id, in: context)
        }
    }
}

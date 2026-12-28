#if DEBUG && targetEnvironment(simulator)
    import Foundation
    import SwiftData

    /// 캘린더 · 상세 화면을 찍을 때 채우는 이번 달 술자리 네 번. 모두 한도 안이다.
    /// 시뮬레이터에서만 컴파일한다 — 실기기에서는 가짜 기록이 iCloud 로 올라간다.
    enum DemoRecords {
        /// 캘린더에서 고르고 상세로 여는 기록.
        static let featuredId = UUID(uuid: (1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4))

        @MainActor static func seed(in context: ModelContext, now: Date) {
            let store = RecordStore(context: context)
            guard store.session(id: featuredId) == nil else { return }
            insert(context, number: 1, now: now, glasses: Glasses(soju: 3, beer: 0, toasts: 2))
            insert(context, number: 2, now: now, glasses: Glasses(soju: 4, beer: 1, toasts: 3))
            insert(context, number: 3, now: now, glasses: Glasses(soju: 2, beer: 1, toasts: 1))
            let featured = insert(context, number: 4, now: now, glasses: Glasses(soju: 3, beer: 1, toasts: 4))
            do {
                try context.save()
                try store.saveReview(featured, condition: 2, companions: ["지민", "민수"], placeName: "성수동",
                                     memo: "천천히 마시고 일찍 들어왔다.")
            } catch { NSLog("데모 기록 저장 실패: %@", String(describing: error)) }
        }

        private struct Glasses {
            let soju, beer, toasts: Int
        }

        /// 날짜는 1일과 오늘 사이를 다섯으로 나눈 자리다. 오늘이 5일 전이면 네 번이 다 다른 날이 되지 않는다.
        @discardableResult
        @MainActor private static func insert(_ context: ModelContext, number: Int, now: Date,
                                              glasses count: Glasses) -> SessionRecord
        {
            let calendar = Calendar.current
            var components = calendar.dateComponents([.year, .month, .day], from: now)
            components.day = max(1, (components.day ?? 1) * number / 5)
            components.hour = 19
            components.minute = 30
            let start = calendar.date(from: components) ?? now
            let id = number == 4 ? featuredId : UUID()
            let record = SessionRecord(id: id, startedAt: start, endedAt: start.addingTimeInterval(2.5 * 3600), limit: 8)
            record.latitude = 37.5445
            record.longitude = 127.0557
            context.insert(record)
            let drinks = Array(repeating: DrinkPresets.soju, count: count.soju) + Array(repeating: DrinkPresets.beer, count: count.beer)
            let kinds = drinks.map { ($0, false) } + Array(repeating: (DrinkPresets.soju, true), count: count.toasts)
            for (index, (kind, isToastOnly)) in kinds.enumerated() {
                context.insert(EntryRecord(kindId: kind.id, kindName: kind.name, alcoholGrams: kind.alcoholGrams,
                                           loggedAt: start.addingTimeInterval(Double(index + 1) * 600),
                                           isToastOnly: isToastOnly, session: record))
            }
            record.totalGrams = drinks.reduce(0) { $0 + $1.alcoholGrams }
            record.toastOnlyCount = count.toasts
            return record
        }
    }
#endif

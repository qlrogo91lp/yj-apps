import Combine
import Foundation

/// 짠 모드 동그라미 아래의 문구. 켜져 있는 동안 비율을 계속 보이고, 누른 직후의 안내가 잠깐 그 자리를 쓴다.
@MainActor final class ToastNotice: ObservableObject {
    typealias Schedule = @MainActor (@escaping @MainActor () -> Void) -> Void

    @Published private var transient: String?
    @Published private var every: Int?
    private var sessionId: UUID?
    private var generation = 0
    private let schedule: Schedule

    init(schedule: @escaping Schedule = ToastNotice.afterTwoSeconds) {
        self.schedule = schedule
    }

    var message: String? {
        transient ?? every.map { "\($0)번 중 1번만 마셔요" }
    }

    /// 모드는 이 기기에서 눌렀는지 상대 기기에서 바꿨는지 가리지 않고 세션 값으로 따라간다.
    func sessionChanged(_ session: LiveSession?) {
        let next = session?.toast.every
        guard session?.id == sessionId else {
            sessionId = session?.id
            every = next
            clear()
            return
        }
        guard next != every else { return }
        every = next
        if next == nil { show("짠 모드 끔") } else { clear() }
    }

    func drank(_ entry: DrinkEntry?) {
        if entry?.isToastOnly == true {
            show("짠만 했어요")
        } else if every != nil {
            clear()
        }
    }

    func undid(_ entry: DrinkEntry?) {
        guard let entry else { return }
        show(entry.isToastOnly ? "짠만 취소됨" : "\(entry.kindName) 1잔 취소됨")
    }

    private func show(_ text: String) {
        generation += 1
        transient = text
        let shown = generation
        schedule { [weak self] in
            guard let self, shown == generation else { return }
            transient = nil
        }
    }

    private func clear() {
        generation += 1
        transient = nil
    }

    static func afterTwoSeconds(_ expire: @escaping @MainActor () -> Void) {
        Task {
            try? await Task.sleep(for: .seconds(2))
            expire()
        }
    }
}

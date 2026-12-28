#if DEBUG
    import Foundation

    /// 스토어 화면을 찍는 데모 실행. `-HanjanDemo <값>` 과 함께
    /// `-HanjanDemoStart HH:mm`(술자리 시작) · `-HanjanDemoNow HH:mm`(화면에 보이는 지금)을 오늘 날짜로 준다.
    /// 데모 동안 저장소가 보는 시계. 시작 시각에서 잔마다 10분씩 가다가 지금 시각으로 넘어간다.
    /// 옵션이 없으면 `time` 이 nil 이라 실제 시계를 쓴다.
    final class DemoClock {
        var time = DemoLaunch.start

        func now() -> Date {
            time ?? Date()
        }

        func advance() {
            time = time?.addingTimeInterval(600)
        }

        func finish() {
            time = DemoLaunch.now
        }
    }

    nonisolated enum DemoLaunch: String {
        /// `calendar` · `detail` 은 iPhone 시뮬레이터에서 지난 기록을 채우고 그 화면을 연다.
        case basic, toast, over, calendar, detail

        var showsHistory: Bool {
            self == .calendar || self == .detail
        }

        static func state(arguments: [String] = ProcessInfo.processInfo.arguments) -> Self? {
            value(of: "-HanjanDemo", in: arguments).flatMap(Self.init(rawValue:))
        }

        static var start: Date? {
            time(of: "-HanjanDemoStart")
        }

        static var now: Date? {
            time(of: "-HanjanDemoNow")
        }

        private static func time(of flag: String) -> Date? {
            guard let parts = value(of: flag, in: ProcessInfo.processInfo.arguments)?.split(separator: ":").compactMap({ Int($0) }),
                  parts.count == 2 else { return nil }
            return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date())
        }

        private static func value(of flag: String, in arguments: [String]) -> String? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
    }
#endif

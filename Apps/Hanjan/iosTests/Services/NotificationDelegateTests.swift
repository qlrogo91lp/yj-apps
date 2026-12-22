import Foundation
@testable import Hanjan
import Testing
import UserNotifications

/// UIKit 처럼 Objective-C 셀렉터로 부른다. `UNNotification` 은 만들 수 없어 같은 이름의 속성을 가진 대역을 넘긴다.
@MainActor struct NotificationDelegateTests {
    private final class FakeNotification: NSObject {
        @objc let request: UNNotificationRequest
        init(userInfo: [String: String]) {
            let content = UNMutableNotificationContent()
            content.userInfo = userInfo
            request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        }
    }

    private final class FakeResponse: NSObject {
        @objc let notification: FakeNotification
        init(userInfo: [String: String]) {
            notification = FakeNotification(userInfo: userInfo)
        }
    }

    /// 완료 핸들러가 메인이 아닌 스레드에서 불리면 UIKit 이 앱을 죽인다(뒤에 있거나 꺼진 앱에서 알림을 누를 때).
    @Test func tappingReviewReminderRoutesAndCompletesOnMainThread() async {
        typealias Method = @convention(c) (AnyObject, Selector, AnyObject, AnyObject, @escaping @convention(block) () -> Void) -> Void
        let delegate = NotificationDelegate()
        let selector = NSSelectorFromString("userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:")
        let method = unsafeBitCast(delegate.method(for: selector), to: Method.self)
        let id = UUID()
        ReviewRouter.shared.sessionId = nil

        let onMain = await withCheckedContinuation { continuation in
            method(delegate, selector, UNUserNotificationCenter.current(), FakeResponse(userInfo: ["sessionId": id.uuidString])) {
                continuation.resume(returning: Thread.isMainThread)
            }
        }

        #expect(onMain)
        #expect(ReviewRouter.shared.sessionId == id)
        ReviewRouter.shared.sessionId = nil
    }

    @Test func onlyReviewReminderStaysInNotificationCenter() async {
        let review = await present(["sessionId": UUID().uuidString])
        let limit = await present([:])

        #expect(review.options == [.banner, .sound, .list])
        #expect(limit.options == [.banner, .sound])
        #expect(review.onMain && limit.onMain)
    }

    private func present(_ userInfo: [String: String]) async -> (options: UNNotificationPresentationOptions, onMain: Bool) {
        typealias Method = @convention(c) (AnyObject, Selector, AnyObject, AnyObject, @escaping @convention(block) (UInt) -> Void) -> Void
        let delegate = NotificationDelegate()
        let selector = NSSelectorFromString("userNotificationCenter:willPresentNotification:withCompletionHandler:")
        let method = unsafeBitCast(delegate.method(for: selector), to: Method.self)

        return await withCheckedContinuation { continuation in
            method(delegate, selector, UNUserNotificationCenter.current(), FakeNotification(userInfo: userInfo)) {
                continuation.resume(returning: (UNNotificationPresentationOptions(rawValue: $0), Thread.isMainThread))
            }
        }
    }
}

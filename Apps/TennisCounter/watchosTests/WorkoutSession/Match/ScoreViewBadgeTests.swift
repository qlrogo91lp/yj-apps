import Foundation
import SwiftUI
@testable import TennisCounter_Watch_App
import Testing

/// 점수 화면 아래 표시의 순서. 화면을 그려서 견준다.
struct ScoreViewBadgeTests {
    /// 폰에서 시작한 경기는 기록이 꺼져 있어도 "보기 전용"을 보인다 — 눌러도 반응이 없는 까닭이 먼저다.
    @Test @MainActor func mirrorShowsViewOnlyEvenWhenRecordingIsOff() throws {
        let recording = try pixels(isDriver: false, isRecordingOff: false)
        let off = try pixels(isDriver: false, isRecordingOff: true)
        #expect(recording == off)
    }

    /// 위 비교가 표시의 차이를 실제로 보는지 확인한다. 워치에서 입력하는 경기는 첫 점수 전에 표시가 바뀐다.
    @Test @MainActor func driverSeesRecordingOffBeforeFirstPoint() throws {
        let recording = try pixels(isDriver: true, isRecordingOff: false)
        let off = try pixels(isDriver: true, isRecordingOff: true)
        #expect(recording != off)
    }

    @MainActor private func pixels(isDriver: Bool, isRecordingOff: Bool) throws -> Data {
        let options = MatchOptions(mode: .oneSet, noAdRule: true, noTieRule: false)
        let view = ScoreView(
            viewModel: ScoreViewModel(options: options),
            isDriver: isDriver,
            isRecordingOff: isRecordingOff,
            onExit: {}
        )
        let image = try #require(ImageRenderer(content: view.frame(width: 162, height: 197)).cgImage)
        return try #require(image.dataProvider?.data as Data?)
    }
}

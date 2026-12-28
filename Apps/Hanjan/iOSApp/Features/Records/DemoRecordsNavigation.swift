#if DEBUG
    import SwiftUI

    /// 데모 실행(`-HanjanDemo calendar` · `detail`)에서 캘린더와 채워 둔 기록의 상세를 연다.
    struct DemoRecordsNavigation: ViewModifier {
        let viewModel: RecordsViewModel
        @State private var detail: UUID?

        func body(content: Content) -> some View {
            content
                .navigationDestination(item: $detail) { RecordDetailView(sessionId: $0) }
                .onAppear(perform: open)
        }

        private func open() {
            #if targetEnvironment(simulator)
                guard let demo = DemoLaunch.state(), demo.showsHistory else { return }
                let today = viewModel.calendar.component(.day, from: DemoLaunch.now ?? Date())
                var components = viewModel.calendar.dateComponents([.year, .month], from: viewModel.currentMonth)
                components.day = max(1, today * 4 / 5)
                viewModel.mode = .calendar
                if let date = viewModel.calendar.date(from: components) { viewModel.select(date) }
                if demo == .detail { detail = DemoRecords.featuredId }
            #endif
        }
    }
#endif

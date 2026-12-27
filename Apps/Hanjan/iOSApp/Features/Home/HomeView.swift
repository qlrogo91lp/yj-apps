import ConnectivityCore
import SwiftData
import SwiftUI

struct HomeView: View {
    @ObservedObject var store: PhoneSessionStore
    @ObservedObject var settings: AppSettings
    var onRecords: () -> Void
    var onSettings: () -> Void
    @Query(sort: \SessionRecord.startedAt, order: .reverse) private var records: [SessionRecord]
    @State private var confirmEnd = false
    @StateObject private var notice = ToastNotice()
    var body: some View {
        NavigationStack {
            Group {
                if let session = store.session {
                    VStack(spacing: 0) {
                        Spacer()
                        TimelineView(.periodic(from: .now, by: 60)) { timeline in
                            VStack(spacing: 4) {
                                Text(ElapsedTime(since: session.startedAt, now: timeline.date).text)
                                    .font(.system(size: 22, weight: .bold))
                                Text("\(ClockFormat.string(session.startedAt)) 시작")
                                    .font(.system(size: 17)).foregroundStyle(.secondary)
                            }
                        }
                        SessionRing(session: session, notice: notice.message).padding(.top, 16)
                        Text(session.ledger.countsByKind().map { "\($0.name) \($0.count)" }.joined(separator: " · "))
                            .font(.system(size: 15)).foregroundStyle(.secondary).padding(.top, 24)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .safeAreaInset(edge: .bottom) {
                        VStack(spacing: 24) {
                            KindChips(kinds: store.kinds, selected: session.currentKindId, onSelect: store.selectKind)
                            DrinkButtons(canUndo: session.ledger.last != nil, toastOnly: session.toastProgress.map { !$0.isDrinkTurn } ?? false,
                                         exceeded: LimitLevel.of(equivalent: session.ledger.sojuEquivalent(), limit: session.limit) == .exceeded,
                                         onUndo: undo, onDrink: drink)
                        }
                        .padding([.horizontal, .top], 16)
                        .padding(.bottom, 24)
                    }
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("종료") { confirmEnd = true }.foregroundStyle(BrandColor.danger)
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(ToastButtonTitle.text(every: session.toast.every), action: store.cycleToast)
                                .foregroundStyle(session.toast.every == nil ? .white : BrandColor.amber)
                        }
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            Text("오늘의 한 잔").font(.title.bold())
                            VStack(alignment: .leading, spacing: 8) {
                                Text("나의 한도").font(.caption).foregroundStyle(.secondary)
                                Text("소주 \(SojuFormat.string(settings.limit))잔").font(.title2.bold())
                            }.padding().frame(maxWidth: .infinity, alignment: .leading).background(
                                BrandColor.surface, in: RoundedRectangle(cornerRadius: 18)
                            )
                            PrimaryButton(title: "시작", action: store.start)
                            MonthSummaryCard(summary: .of(records, month: Date()))
                            HStack { Text("최근 기록").font(.headline); Spacer(); Button("전체 보기", action: onRecords) }
                            ForEach(Array(records.filter { $0.endedAt != nil }.prefix(3))) { record in
                                Button(action: onRecords) { RecentSessionRow(record: record) }.buttonStyle(.plain)
                            }
                        }.padding()
                    }
                }
            }
            .background(BrandColor.background)
            .onReceive(store.$session) { notice.sessionChanged($0) }
            // confirmationDialog 는 iOS 26 부터 붙은 뷰를 가리키는 말풍선이 되어 질문과 취소가 숨는다. 가운데 alert 로 둘 다 보인다.
            .alert(EndConfirmCopy.title(isEmpty: isEmptySession), isPresented: $confirmEnd) {
                Button("취소", role: .cancel) {}
                Button("종료", role: .destructive, action: store.end)
            } message: {
                if isEmptySession { Text(EndConfirmCopy.emptyMessage) }
            }
        }.preferredColorScheme(.dark)
    }

    private var isEmptySession: Bool {
        store.session?.ledger.drinkEntries.isEmpty ?? false
    }

    private func drink() {
        store.tapMain()
        notice.drank(store.session?.ledger.last)
    }

    private func undo() {
        let entry = store.session?.ledger.last
        store.undo()
        notice.undid(entry)
    }
}

#Preview {
    if let container = try? ModelContainer(for: Schema(HanjanSchema.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true)) {
        let settings = AppSettings()
        HomeView(
            store: PhoneSessionStore(
                connectivity: ConnectivityService(),
                archive: SessionArchive(context: container.mainContext),
                settings: settings
            ),
            settings: settings,
            onRecords: {},
            onSettings: {}
        ).modelContainer(container)
    }
}

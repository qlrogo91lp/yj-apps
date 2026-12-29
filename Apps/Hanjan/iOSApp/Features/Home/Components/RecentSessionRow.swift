import SwiftUI

struct RecentSessionRow: View {
    let record: SessionRecord
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(RecordFormat.day(record.startedAt))
                PlaceTimeLine(
                    lead: RecordFormat.subtitle(placeName: record.placeName, companions: []),
                    time: RecordFormat.timeRange(record.startedAt, record.endedAt),
                    isStacked: dynamicTypeSize.isAccessibilitySize
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(SojuFormat.string(record.sojuEquivalent))잔").bold()
        }.padding(.vertical, 8)
    }
}

#Preview { RecentSessionRow(record: SessionRecord()) }

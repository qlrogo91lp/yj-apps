import SwiftUI

struct RecentSessionRow: View {
    let record: SessionRecord
    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(RecordFormat.day(record.startedAt))
                if let place = record.placeName, !place.isEmpty { Text(place).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text("\(SojuFormat.string(record.sojuEquivalent))잔").bold()
        }.padding(.vertical, 8)
    }
}

#Preview { RecentSessionRow(record: SessionRecord()) }

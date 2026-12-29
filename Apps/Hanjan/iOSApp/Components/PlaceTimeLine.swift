import SwiftUI

/// 기록 한 줄의 둘째 줄. "잠실동 19:30 – 21:00"
/// 자리가 모자라면 앞부분(장소·함께한 사람)을 줄이고 시간은 자르지 않는다. 글꼴과 색은 쓰는 쪽이 정한다.
struct PlaceTimeLine: View {
    let lead: String?
    let time: String

    var body: some View {
        HStack(spacing: 4) {
            if let lead {
                Text(lead)
                    .lineLimit(1)
            }
            Text(time)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .layoutPriority(1)
        }
    }
}

#Preview {
    VStack(alignment: .leading) {
        PlaceTimeLine(lead: "잠실동", time: "19:30 – 21:00")
        PlaceTimeLine(lead: "아주 긴 이름의 동네 · 지민, 민수, 서연, 도윤, 하준, 지우", time: "23:40 – 01:05")
        PlaceTimeLine(lead: nil, time: "19:30 – 21:00")
    }
    .padding()
}

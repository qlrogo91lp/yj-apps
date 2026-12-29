import SwiftUI

/// 기록 한 줄의 둘째 줄. "잠실동 19:30 – 21:00"
/// 자리가 모자라면 앞부분(장소·함께한 사람)을 줄이고 시간은 자르지 않는다. 글꼴과 색은 쓰는 쪽이 정한다.
struct PlaceTimeLine: View {
    let lead: String?
    let time: String
    /// 손쉬운 사용의 큰 글자에서는 한 줄에 다 들어가지 않아 시간을 아랫줄로 내린다.
    var isStacked = false

    var body: some View {
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            if let lead {
                Text(lead)
                    .lineLimit(1)
            }
            Text(time)
                .monospacedDigit()
                .lineLimit(isStacked ? 2 : 1)
                .fixedSize(horizontal: !isStacked, vertical: true)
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

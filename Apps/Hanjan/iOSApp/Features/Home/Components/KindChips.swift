import SwiftUI

struct KindChips: View {
    let kinds: [DrinkKind]
    let selected: UUID
    let onSelect: (UUID) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(kinds) { kind in
                        Button { onSelect(kind.id) } label: { label(kind) }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(kind.id == selected ? .isSelected : [])
                            .id(kind.id)
                    }
                }
            }
            .scrollClipDisabled()
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
            .onChange(of: selected) { _, id in
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func label(_ kind: DrinkKind) -> some View {
        let isSelected = kind.id == selected
        // 굵은 글자의 폭을 늘 잡아 둬, 고를 때 옆 버튼이 밀리지 않는다.
        return Text(kind.name)
            .fontWeight(.bold)
            .hidden()
            .overlay { Text(kind.name).fontWeight(isSelected ? .bold : .regular) }
            .font(.system(size: 20))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(isSelected ? BrandColor.amber.opacity(0.2) : BrandColor.surface, in: Capsule())
            .overlay {
                if isSelected {
                    Capsule().strokeBorder(BrandColor.amber, lineWidth: 2)
                }
            }
            .foregroundStyle(isSelected ? BrandColor.amber : .primary)
            .contentShape(Capsule())
            .accessibilityLabel(kind.name)
    }
}

#Preview { KindChips(kinds: DrinkPresets.all, selected: DrinkPresets.soju.id, onSelect: { _ in }) }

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
                        Button(kind.name) { onSelect(kind.id) }
                            .font(.system(size: 20))
                            .buttonStyle(.plain)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(kind.id == selected ? BrandColor.amber.opacity(0.2) : BrandColor.surface, in: Capsule())
                            .foregroundStyle(kind.id == selected ? BrandColor.amber : .primary)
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
}

#Preview { KindChips(kinds: DrinkPresets.all, selected: DrinkPresets.soju.id, onSelect: { _ in }) }

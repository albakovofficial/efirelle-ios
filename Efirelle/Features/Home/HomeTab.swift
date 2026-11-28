import SwiftUI

/// Вкладки главной: ваши каналы в эфире и рекомендации.
enum HomeTab: String, CaseIterable, Identifiable {
    case following
    case recommended

    var id: Self { self }

    var title: String {
        switch self {
        case .following: "Отслеживаемые"
        case .recommended: "Рекомендации"
        }
    }
}

/// Переключатель вкладок на всю ширину: белая подложка, выбранная половина — синяя и плавно переезжает.
struct HomeTabPills: View {
    @Binding var selection: HomeTab
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 4) {
            ForEach(HomeTab.allCases) { tab in
                let isSelected = tab == selection
                Button {
                    withAnimation(.snappy(duration: 0.3)) { selection = tab }
                } label: {
                    Text(tab.title)
                        .font(.brandCallout)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(isSelected ? .white : Palette.inkSoft)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: Radius.m)
                                    .fill(Palette.accent)
                                    .matchedGeometryEffect(id: "tab", in: pill)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(4)
        .background(Palette.surface, in: .rect(cornerRadius: Radius.l))
        .sensoryFeedback(.selection, trigger: selection)
    }
}

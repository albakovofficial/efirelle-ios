import SwiftUI

/// Вкладки главной.
enum HomeTab: String, CaseIterable, Identifiable {
    case following
    case live
    case clips

    var id: Self { self }

    var title: String {
        switch self {
        case .following: "Отслеживаемое"
        case .live: "В эфире"
        case .clips: "Клипы"
        }
    }
}

/// Вкладки-таблетки: выбранная — синяя, остальные — белые.
struct HomeTabPills: View {
    @Binding var selection: HomeTab
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 6) {
            ForEach(HomeTab.allCases) { tab in
                let isSelected = tab == selection
                Button {
                    withAnimation(.snappy(duration: 0.25)) { selection = tab }
                } label: {
                    Text(tab.title)
                        .font(.brandCallout)
                        .foregroundStyle(isSelected ? .white : Palette.inkSoft)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 38)
                        .background {
                            if isSelected {
                                Capsule().fill(Palette.accent).matchedGeometryEffect(id: "pill", in: pill)
                            } else {
                                Capsule().fill(Palette.surface)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

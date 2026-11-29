import SwiftUI

/// Логотип Efirelle (с большой буквы): двойная «ll» — индикатор громкости,
/// над низкой полоской — красная точка эфира, как на иконке.
struct LogoView: View {
    var size: CGFloat = 24

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 0) {
            Text("Efire")
            // Полоски толщиной со штрих букв, расстояния — как между буквами (с поправкой на сжатый трекинг).
            LevelBar(height: size * 0.84, width: size * 0.16, color: BrandMark.blue)
                .padding(.leading, size * 0.11)
                .padding(.trailing, size * 0.05)
            LevelBar(height: size * 0.54, width: size * 0.16, color: BrandMark.turquoise)
                .overlay(alignment: .top) {
                    Circle()
                        .fill(BrandMark.red)
                        .frame(width: size * 0.16, height: size * 0.16)
                        .offset(y: -size * 0.23)
                }
                .padding(.leading, size * 0.05)
                .padding(.trailing, size * 0.12)
            Text("e")
        }
        .font(.system(size: size, weight: .heavy))
        .kerning(-size * 0.045)
        .foregroundStyle(Palette.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Efirelle")
    }
}

private struct LevelBar: View {
    let height: CGFloat
    let width: CGFloat
    let color: Color

    var body: some View {
        Capsule()
            .fill(color)
            .frame(width: width, height: height)
    }
}

#Preview {
    LogoView(size: 48)
        .padding()
}

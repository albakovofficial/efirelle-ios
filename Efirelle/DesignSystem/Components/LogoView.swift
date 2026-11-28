import SwiftUI

/// Логотип Efirelle (с большой буквы): двойная «ll» — индикатор громкости,
/// над низкой полоской — красная точка эфира, как на иконке.
struct LogoView: View {
    var size: CGFloat = 24

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 0) {
            Text("Efire")
            LevelBar(height: size * 0.74, width: size * 0.12, color: BrandMark.blue)
                .padding(.leading, size * 0.05)
                .padding(.trailing, size * 0.03)
            LevelBar(height: size * 0.46, width: size * 0.12, color: BrandMark.turquoise)
                .overlay(alignment: .top) {
                    Circle()
                        .fill(BrandMark.red)
                        .frame(width: size * 0.12, height: size * 0.12)
                        .offset(y: -size * 0.18)
                }
                .padding(.leading, size * 0.03)
                .padding(.trailing, size * 0.06)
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

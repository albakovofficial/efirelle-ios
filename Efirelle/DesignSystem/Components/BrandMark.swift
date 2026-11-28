import SwiftUI

/// Знак Efirelle (как на иконке): высокая синяя и низкая бирюзовая полоски — уровень звука,
/// красная точка над низкой — «в эфире». Каждую часть можно «вырастить» от 0 до 1 — для анимации запуска.
/// Геометрия и цвета — те же, что у иконки приложения (рамка знака 367 × 430). Цвета не меняются в тёмной теме.
struct BrandMark: View {
    var tall: CGFloat = 1
    var short: CGFloat = 1
    var dot: CGFloat = 1
    /// Волна от точки: во сколько раз разошлась и насколько видна.
    var haloScale: CGFloat = 1
    var haloOpacity: CGFloat = 0

    /// Цвета иконки — одинаковые в светлой и тёмной теме.
    static let blue = Color(hex: 0x2F5BDE)
    static let turquoise = Color(hex: 0x22C3E6)
    static let red = Color(hex: 0xD9303A)

    private static let width: CGFloat = 367
    private static let height: CGFloat = 430

    var body: some View {
        GeometryReader { proxy in
            let k = proxy.size.width / Self.width
            HStack(alignment: .bottom, spacing: 81 * k) {
                bar(Self.blue, k: k, full: 430, progress: tall)
                bar(Self.turquoise, k: k, full: 268, progress: short)
            }
            .frame(width: Self.width * k, height: Self.height * k, alignment: .bottom)
            .overlay(alignment: .topTrailing) {
                ZStack {
                    Circle()
                        .strokeBorder(Self.red, lineWidth: 10 * k)
                        .scaleEffect(haloScale)
                        .opacity(haloOpacity)
                    Circle()
                        .fill(Self.red)
                        .scaleEffect(0.3 + 0.7 * dot)
                        .opacity(dot)
                }
                .frame(width: 92 * k, height: 92 * k)
                .offset(x: -25.5 * k, y: -6 * k)
            }
        }
        .aspectRatio(Self.width / Self.height, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// Полоска растёт снизу вверх из круга; капсула остаётся капсулой на любом этапе.
    private func bar(_ color: Color, k: CGFloat, full: CGFloat, progress: CGFloat) -> some View {
        let width = 143 * k
        return Capsule()
            .fill(color)
            .frame(width: width, height: width + (full * k - width) * progress)
            .opacity(min(1, progress * 4))
    }
}

#Preview {
    BrandMark()
        .frame(width: 120)
        .padding()
}

import SwiftUI

/// Когда никто не в эфире: спокойная карточка со знаком иконки — полоски «дышат», точка эфира на месте.
struct QuietCard: View {
    var body: some View {
        HStack(spacing: Spacing.m) {
            BreathingBars()
            VStack(alignment: .leading, spacing: 2) {
                Text("Эфиров сейчас нет")
                    .font(.brandHeadline)
                    .foregroundStyle(Palette.ink)
                Text("Пришлём уведомление, когда ваши стримеры начнут трансляцию")
                    .font(.brandCaption)
                    .foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(Spacing.m)
        .background(Palette.surface, in: .rect(cornerRadius: Radius.l))
        .accessibilityElement(children: .combine)
    }
}

/// Знак иконки (полоски и красная точка): полоски медленно «дышат» по очереди;
/// при «Уменьшении движения» стоят на месте.
private struct BreathingBars: View {
    @State private var isUp = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        BrandMark(tall: isUp ? 1 : 0.55, short: isUp ? 0.45 : 1, dot: 1)
            .frame(width: 26)
            .frame(width: 30, height: 32)
            .animation(reduceMotion ? nil : .easeInOut(duration: 1.1).repeatForever(), value: isUp)
            .onAppear { isUp = !reduceMotion }
    }
}

#Preview {
    QuietCard()
        .padding()
        .background(Palette.background)
}

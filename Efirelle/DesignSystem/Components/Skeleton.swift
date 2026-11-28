import SwiftUI

/// Заготовка экрана, пока грузятся данные: серые блоки в форме будущего контента с мягким бликом.
/// Экран не прыгает, когда данные приходят, и сразу понятно, что сейчас появится.
enum SkeletonKind: Sendable {
    /// Крупные карточки эфиров (главная, категория).
    case cards
    /// Сетка плиток (категории в поиске и первом запуске).
    case grid
    /// Строки каналов (отслеживаемые, списки).
    case rows
    /// Экран канала: плеер, автор, чат.
    case watch
    /// Настройки и формы.
    case form
}

struct SkeletonView: View {
    let kind: SkeletonKind
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        content
            .shimmering()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Загрузка")
            .accessibilityAddTraits(.updatesFrequently)
    }

    @ViewBuilder
    private var content: some View {
        switch kind {
        case .cards:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: Spacing.l, alignment: .top)], spacing: Spacing.l) {
                ForEach(0..<(horizontalSizeClass == .regular ? 6 : 3), id: \.self) { _ in
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        SkeletonBlock(cornerRadius: Radius.l).aspectRatio(16 / 9, contentMode: .fit)
                        HStack(spacing: Spacing.s) {
                            SkeletonBlock(cornerRadius: 20).frame(width: 40, height: 40)
                            VStack(alignment: .leading, spacing: 6) {
                                SkeletonBlock().frame(height: 14).frame(maxWidth: 220)
                                SkeletonBlock().frame(height: 12).frame(maxWidth: 140)
                            }
                        }
                    }
                }
            }
        case .grid:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Spacing.s)], spacing: Spacing.l) {
                ForEach(0..<(horizontalSizeClass == .regular ? 12 : 6), id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 6) {
                        SkeletonBlock(cornerRadius: Radius.l).aspectRatio(4 / 5, contentMode: .fit)
                        SkeletonBlock().frame(height: 12).frame(maxWidth: 100)
                    }
                }
            }
        case .rows:
            VStack(spacing: Spacing.xs) {
                ForEach(0..<6, id: \.self) { _ in
                    HStack(spacing: Spacing.s) {
                        SkeletonBlock(cornerRadius: Radius.m).frame(width: 112, height: 63)
                        VStack(alignment: .leading, spacing: 6) {
                            SkeletonBlock().frame(height: 14).frame(maxWidth: 180)
                            SkeletonBlock().frame(height: 12).frame(maxWidth: 120)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(Spacing.xs)
                }
            }
        case .watch:
            VStack(alignment: .leading, spacing: Spacing.l) {
                SkeletonBlock(cornerRadius: Radius.xl).aspectRatio(16 / 9, contentMode: .fit)
                HStack(spacing: Spacing.s) {
                    SkeletonBlock(cornerRadius: 24).frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 6) {
                        SkeletonBlock().frame(height: 16).frame(maxWidth: 160)
                        SkeletonBlock().frame(height: 12).frame(maxWidth: 100)
                    }
                }
                SkeletonBlock().frame(height: 22).frame(maxWidth: 300)
                SkeletonBlock(cornerRadius: Radius.m).frame(height: 50)
                SkeletonBlock(cornerRadius: Radius.l).frame(height: 220)
            }
        case .form:
            VStack(alignment: .leading, spacing: Spacing.m) {
                ForEach(0..<3, id: \.self) { _ in
                    SkeletonBlock().frame(height: 12).frame(maxWidth: 120)
                    SkeletonBlock(cornerRadius: Radius.l).frame(height: 120)
                }
            }
        }
    }
}

/// Серый блок заготовки.
struct SkeletonBlock: View {
    var cornerRadius: CGFloat = 6

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(Palette.surfaceMuted)
    }
}

private struct Shimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        content
            .overlay {
                if !reduceMotion {
                    GeometryReader { proxy in
                        LinearGradient(
                            colors: [.clear, Palette.highlight, .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: proxy.size.width * 0.6)
                        .offset(x: phase * proxy.size.width * 1.6)
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { phase = 1 }
            }
    }
}

extension View {
    /// Мягкий блик, бегущий по заготовке. При «Уменьшении движения» — без анимации.
    func shimmering() -> some View {
        modifier(Shimmer())
    }
}

#Preview {
    ScrollView {
        SkeletonView(kind: .watch).padding()
    }
}

import SwiftUI

/// Раскладка для больших экранов (iPad, широкое окно): на iPhone ничего не меняет.
enum AdaptiveLayout {
    /// Ширина текста и форм: длинные строки на iPad читать тяжело.
    static let readableWidth: CGFloat = 720
    /// Ширина лент и сеток: карточки не растягиваются на весь 13-дюймовый экран.
    static let contentWidth: CGFloat = 1280

    /// Крупные карточки эфиров: одна колонка на iPhone, две-три на iPad.
    static let cardColumns = [GridItem(.adaptive(minimum: 320, maximum: 620), spacing: Spacing.l, alignment: .top)]
    /// Плитки категорий: две на iPhone, четыре-шесть на iPad.
    static let tileColumns = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: Spacing.s, alignment: .top)]
}

extension View {
    /// Ограничить ширину и поставить по центру.
    func centered(maxWidth: CGFloat = AdaptiveLayout.readableWidth) -> some View {
        frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
    }
}

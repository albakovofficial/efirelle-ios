import SwiftUI

/// Крупная обложка категории: значок и название прямо на обложке, под ней — сколько смотрят и группа.
struct CategoryCardView: View {
    let category: StreamCategory

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ThumbnailView(tone: category.tone)
                .aspectRatio(4 / 5, contentMode: .fit)
                .overlay {
                    Image(systemName: category.symbol)
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(category.tone.ink)
                        .offset(y: -18)
                }
                .overlay(alignment: .bottomLeading) {
                    Text(category.name)
                        .font(.system(.title3, weight: .heavy))
                        .foregroundStyle(category.tone.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .padding(Spacing.s)
                }
            HStack(spacing: 5) {
                if category.liveCount > 0 {
                    Circle().fill(Palette.live).frame(width: 6, height: 6)
                    Text(Formatters.count(category.viewers, .viewers))
                        .foregroundStyle(Palette.ink)
                } else {
                    Text("Не в эфире").foregroundStyle(Palette.muted)
                }
                Text("· \(category.group)").foregroundStyle(Palette.muted)
            }
            .font(.brandCaption)
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    CategoryCardView(category: MockData.categories[0])
        .frame(width: 170)
        .padding()
}

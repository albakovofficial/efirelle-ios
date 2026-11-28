import SwiftUI

/// Первый запуск: три коротких шага. Любой можно пропустить — приложение работает и без них.
struct OnboardingView: View {
    let onFinish: () -> Void

    @Environment(\.streamRepository) private var repository
    @Environment(Session.self) private var session
    @Environment(PushNotifications.self) private var push
    @State private var model = OnboardingModel()

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch model.step {
                case .categories: CategoriesStep(model: model)
                case .channels: ChannelsStep(model: model)
                case .notifications: NotificationsStep()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            footer
        }
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background(Palette.background)
        .animation(.snappy, value: model.step)
        .task { await model.loadCategories(from: repository) }
        .task(id: model.step) {
            if model.step == .channels { await model.loadChannels(from: repository) }
        }
    }

    private var header: some View {
        HStack {
            if model.step != .categories {
                Button { model.back() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: TapTarget.minimum, height: TapTarget.minimum)
                }
                .accessibilityLabel("Назад")
            }
            Spacer()
            StepDots(current: model.step.rawValue, total: OnboardingModel.Step.allCases.count)
            Spacer()
            Button("Пропустить") { skip() }
                .font(.brandCallout)
                .frame(minHeight: TapTarget.minimum)
        }
        .foregroundStyle(Palette.inkSoft)
        .padding(.horizontal, Spacing.m)
        .padding(.top, Spacing.xs)
    }

    private var footer: some View {
        VStack(spacing: Spacing.xs) {
            Button(action: primary) {
                Group {
                    if model.isFinishing {
                        ProgressView().tint(.white)
                    } else {
                        Text(primaryTitle)
                    }
                }
                .font(.brandHeadline)
                .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.accent)
            .disabled(!model.canContinue || model.isFinishing)
            .buttonBorderShape(.roundedRectangle(radius: Radius.l))

            if model.step == .notifications {
                Button("Не сейчас") { Task { await finish(allowNotifications: false) } }
                    .font(.brandCallout)
                    .foregroundStyle(Palette.muted)
                    .frame(minHeight: TapTarget.minimum)
            }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.bottom, Spacing.m)
        .padding(.top, Spacing.s)
    }

    private var primaryTitle: String {
        switch model.step {
        case .categories:
            model.canContinue ? "Дальше" : "Выберите хотя бы одну"
        case .channels:
            model.isPicked(anyOf: model.channels.value ?? []) ? "Отслеживать и дальше" : "Дальше"
        case .notifications:
            "Включить уведомления"
        }
    }

    private func primary() {
        switch model.step {
        case .categories, .channels:
            model.next()
        case .notifications:
            Task { await finish(allowNotifications: true) }
        }
    }

    private func finish(allowNotifications: Bool) async {
        let follows = await model.applyFollows(signedIn: session.viewer != nil, repository: repository)
        if allowNotifications {
            await push.requestAuthorization(using: repository)
        }
        Analytics.track(.onboardingCompleted, [
            "categories": .int(model.pickedCategories.count),
            "follows": .int(follows),
            "notifications": .bool(allowNotifications),
        ])
        onFinish()
    }

    private func skip() {
        Analytics.track(.onboardingSkipped, ["step": .int(model.step.rawValue)])
        onFinish()
    }
}

private extension OnboardingModel {
    func isPicked(anyOf channels: [ChannelStatus]) -> Bool {
        channels.contains { isPicked(channel: $0.id) }
    }
}

/// Точки прогресса: «шаг 2 из 3».
private struct StepDots: View {
    let current: Int
    let total: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { index in
                Capsule()
                    .fill(index == current ? Palette.accent : Palette.line)
                    .frame(width: index == current ? 22 : 8, height: 8)
            }
        }
        .animation(.snappy, value: current)
        .accessibilityElement()
        .accessibilityLabel("Шаг \(current + 1) из \(total)")
    }
}

private struct StepTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .font(.system(.largeTitle, weight: .heavy))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.brandBody)
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Шаг 1: категории

private struct CategoriesStep: View {
    let model: OnboardingModel
    @Environment(\.streamRepository) private var repository

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: Spacing.s)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                StepTitle(title: "Что вам интересно?", subtitle: "Выберите несколько тем — подберём каналы и эфиры под вас.")
                LoadStateView(state: model.categories, retry: { await model.loadCategories(from: repository) }, skeleton: .grid) { categories in
                    LazyVGrid(columns: columns, spacing: Spacing.s) {
                        ForEach(categories) { category in
                            CategoryChoice(category: category, isPicked: model.isPicked(category: category.id)) {
                                model.toggle(category: category.id)
                            }
                        }
                    }
                }
                .frame(minHeight: 200)
            }
            .padding(Spacing.l)
        }
    }
}

private struct CategoryChoice: View {
    let category: StreamCategory
    let isPicked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                HStack {
                    Image(systemName: category.symbol)
                        .font(.system(size: 24, weight: .semibold))
                    Spacer()
                    Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(isPicked ? Palette.accent : category.tone.ink.opacity(0.4))
                        .contentTransition(.symbolEffect(.replace))
                }
                Spacer(minLength: 0)
                Text(category.name)
                    .font(.brandHeadline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .multilineTextAlignment(.leading)
            }
            .foregroundStyle(category.tone.ink)
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
            .background(category.tone.surface, in: .rect(cornerRadius: Radius.l))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.l)
                    .strokeBorder(isPicked ? Palette.accent : .clear, lineWidth: 3)
            }
            .scaleEffect(isPicked ? 0.97 : 1)
            .animation(.snappy(duration: 0.2), value: isPicked)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isPicked)
        .accessibilityLabel(category.name)
        .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Шаг 2: каналы

private struct ChannelsStep: View {
    let model: OnboardingModel
    @Environment(\.streamRepository) private var repository

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                StepTitle(title: "Кого отслеживать", subtitle: "Покажем их эфиры на главной и пришлём уведомление, когда начнут.")
                LoadStateView(state: model.channels, retry: { await model.loadChannels(from: repository) }, skeleton: .rows) { channels in
                    if channels.isEmpty {
                        Text("Пока предложить некого — каналы появятся, когда авторы начнут эфиры.")
                            .font(.brandBody)
                            .foregroundStyle(Palette.muted)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(channels) { status in
                                ChannelChoice(status: status, isPicked: model.isPicked(channel: status.id)) {
                                    model.toggle(channel: status.id)
                                }
                                if status.id != channels.last?.id {
                                    Divider().padding(.leading, 64)
                                }
                            }
                        }
                        .padding(.horizontal, Spacing.s)
                        .background(Palette.surface, in: .rect(cornerRadius: Radius.l))
                    }
                }
                .frame(minHeight: 200)
            }
            .padding(Spacing.l)
        }
    }
}

private struct ChannelChoice: View {
    let status: ChannelStatus
    let isPicked: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: Spacing.s) {
            AvatarView(channel: status.channel, size: .large, ring: status.stream == nil ? nil : .live)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.channel.name)
                    .font(.brandCallout)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(detail)
                    .font(.brandCaption)
                    .foregroundStyle(status.stream == nil ? Palette.muted : Palette.live)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: action) {
                Label(isPicked ? "Отслеживаете" : "Отслеживать", systemImage: isPicked ? "checkmark" : "plus")
                    .labelStyle(.titleAndIcon)
                    .font(.brandCaption)
                    .padding(.horizontal, Spacing.s)
                    .frame(minHeight: 36)
                    .foregroundStyle(isPicked ? Palette.inkSoft : .white)
                    .background(isPicked ? Palette.surfaceMuted : Palette.accent, in: .capsule)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .frame(minHeight: TapTarget.minimum)
            .followFeedback(isFollowing: isPicked)
            .accessibilityLabel(isPicked ? "Не отслеживать \(status.channel.name)" : "Отслеживать \(status.channel.name)")
        }
        .padding(.vertical, Spacing.s)
    }

    private var detail: String {
        if let stream = status.stream {
            "В эфире · \(stream.category)"
        } else {
            Formatters.count(status.channel.followers, .followers)
        }
    }
}

// MARK: - Шаг 3: уведомления

private struct NotificationsStep: View {
    @State private var appeared = false

    var body: some View {
        VStack(spacing: Spacing.xl) {
            Spacer(minLength: 0)
            ZStack {
                Circle().fill(Palette.surfaceMuted).frame(width: 168, height: 168)
                Circle().fill(Tone.lavender.surface).frame(width: 120, height: 120)
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundStyle(Palette.live, Palette.accent)
                    .symbolEffect(.bounce, options: .repeat(2), value: appeared)
            }
            .accessibilityHidden(true)
            VStack(spacing: Spacing.xs) {
                Text("Не пропускайте эфиры")
                    .font(.system(.largeTitle, weight: .heavy))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("Пришлём уведомление, когда канал, который вы отслеживаете, начнёт эфир. Не чаще раза в полчаса на канал.")
                    .font(.brandBody)
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(Spacing.l)
        .onAppear { appeared = true }
    }
}

#Preview {
    OnboardingView {}
        .environment(Session())
        .environment(PushNotifications())
        .environment(\.streamRepository, MockStreamRepository())
}

import SwiftUI

/// Панель чата эфира.
struct ChatView: View {
    let model: ChatViewModel
    @Environment(\.colorScheme) private var colorScheme
    /// Под эфиром на iPhone: на весь экран без скруглённой карточки, как на Twitch.
    var isEmbedded = false
    /// Поверх видео в горизонтали: полупрозрачный тёмный фон, светлый текст.
    var isOverlay = false

    @Environment(\.streamRepository) private var repository
    @Environment(Session.self) private var session
    @State private var showsSignIn = false

    var body: some View {
        @Bindable var bindable = model
        VStack(spacing: 0) {
            header
            Divider()
            if let pin = model.visiblePin {
                PinnedMessageCard(
                    pin: pin,
                    canUnpin: canModerate,
                    emoteImages: model.emoteImages,
                    onHide: { withAnimation(.snappy) { model.hidePin() } },
                    onUnpin: { Task { await model.unpin(using: repository) } }
                )
                .padding(.horizontal, Spacing.s)
                .padding(.top, Spacing.xs)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            messages
            if let notice = model.notice {
                Text(notice)
                    .font(.brandCaption)
                    .foregroundStyle(Palette.inkSoft)
                    .padding(.horizontal, Spacing.m)
                    .padding(.vertical, Spacing.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.background)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            Divider()
            if let viewer = session.viewer {
                if model.isOwner {
                    ChatShieldBar(rules: model.rules) { patch in
                        Task { await model.updateRules(patch, using: repository) }
                    }
                    .padding(.horizontal, Spacing.m)
                    .padding(.top, Spacing.xs)
                }
                ChatComposer(
                    draft: $bindable.draft,
                    canSend: model.canSend,
                    sparks: viewer.sparks,
                    replyTarget: model.replyTarget,
                    hint: model.isOwner ? nil : model.rules.hint,
                    emotes: model.emotes,
                    emoteImages: model.emoteImages,
                    onCancelReply: { model.replyTarget = nil },
                    onInsertEmote: { model.insert($0) },
                    onSend: { Task { await model.send(using: repository) } }
                )
            } else {
                Button {
                    showsSignIn = true
                } label: {
                    Text("Войдите, чтобы писать в чат и участвовать в прогнозах")
                        .font(.brandCallout)
                        .frame(maxWidth: .infinity, minHeight: TapTarget.minimum)
                }
                .buttonStyle(.borderedProminent)
                .padding(Spacing.s)
            }
        }
        .background(isOverlay ? AnyShapeStyle(Color.black.opacity(0.38)) : AnyShapeStyle(Palette.surface), in: .rect(cornerRadius: isOverlay ? Radius.l : (isEmbedded ? 0 : Radius.xl)))
        .environment(\.colorScheme, isOverlay ? .dark : colorScheme)
        .animation(.snappy, value: model.visiblePin)
        .task(id: model.prediction?.id) { await model.runPredictionCountdown() }
        .task(id: model.pinned) { await model.runPinExpiry() }
        .task(id: model.emotes) { await model.loadEmoteImages() }
        .task(id: model.notice) {
            guard model.notice != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            model.clearNotice()
        }
        // Верный прогноз начисляет искры — обновляем баланс.
        .onChange(of: model.prediction?.status) { _, status in
            if status == .resolved { Task { await session.refresh(using: repository) } }
        }
        .signInSheet(isPresented: $showsSignIn)
    }

    private var header: some View {
        @Bindable var bindable = model
        return HStack {
            Text("Чат")
                .font(.brandHeadline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Picker("Показывать", selection: $bindable.scope) {
                ForEach(ChatViewModel.Scope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, isEmbedded ? Spacing.xs : Spacing.s)
    }

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.s) {
                    if let prediction = model.prediction {
                        PredictionCardView(
                            prediction: prediction,
                            timeLeft: model.predictionTimeLeft,
                            isOpen: model.isPredictionOpen,
                            canVote: session.viewer != nil && !model.isOwner,
                            onVote: { outcome in Task { await model.vote(for: outcome, using: repository) } }
                        )
                    }
                    if model.visibleEntries.isEmpty {
                        Text("Сообщений пока нет — напишите первым")
                            .font(.brandCaption)
                            .foregroundStyle(Palette.muted)
                            .frame(maxWidth: .infinity)
                    }
                    ForEach(model.visibleEntries) { entry in
                        ChatEntryRow(
                            entry: entry,
                            actions: actions(for: entry),
                            emoteImages: model.emoteImages,
                            username: session.viewer?.username
                        )
                        .id(entry.id)
                    }
                }
                .padding(Spacing.m)
            }
            .defaultScrollAnchor(.bottom)
            .id(model.historyID)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.visibleEntries.last?.id) { _, lastID in
                guard let lastID else { return }
                withAnimation(.snappy) { proxy.scrollTo(lastID, anchor: .bottom) }
            }
        }
    }

    /// Автор эфира и модераторы закрепляют и открепляют сообщения.
    private var canModerate: Bool {
        model.isOwner || session.viewer?.role == .admin
    }

    /// Действия доступны вошедшему зрителю: с чужими сообщениями — всё, со своими — только закрепить.
    private func actions(for entry: ChatEntry) -> ChatEntryRow.Actions? {
        guard let viewer = session.viewer, case .message(let message) = entry else { return nil }
        let isOwn = message.authorId == viewer.id
        guard !isOwn || canModerate else { return nil }
        return ChatEntryRow.Actions(
            isOwn: isOwn,
            canDelete: !isOwn && (model.isOwner || viewer.role == .admin),
            canBan: !isOwn && model.isOwner,
            canPin: canModerate,
            reply: { model.replyTarget = message },
            report: { reason in Task { await model.report(message, reason: reason, using: repository) } },
            hideAuthor: { Task { await model.hideAuthor(of: message, using: repository) } },
            delete: { Task { await model.delete(message, using: repository) } },
            ban: { minutes in Task { await model.ban(message, minutes: minutes, using: repository) } },
            pin: { minutes in Task { await model.pin(message, minutes: minutes, using: repository) } }
        )
    }
}

#Preview {
    ChatView(model: ChatViewModel(channelID: "timur"))
        .frame(height: 600)
        .padding()
        .background(Palette.background)
        .environment(Session())
        .environment(PushNotifications())
}

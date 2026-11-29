import SwiftUI

@main
struct EfirelleApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let repository: any StreamRepository = APIStreamRepository()
    @State private var session = Session()
    @State private var showsLaunch = true
    @State private var showsOnboarding = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                // Пока идёт заставка, приложение чуть отдалено — при её исчезновении мягко «подъезжает».
                .scaleEffect(showsLaunch ? 0.96 : 1)
                .overlay {
                    if showsLaunch {
                        LaunchAnimationView {
                            withAnimation(.smooth(duration: 0.75)) { showsLaunch = false }
                            // Первый запуск — когда заставка растворится, знакомим с приложением.
                            if OnboardingStore.isNeeded() {
                                Task {
                                    try? await Task.sleep(for: .milliseconds(550))
                                    showsOnboarding = true
                                }
                            }
                        }
                        // Уходит, растворяясь и чуть увеличиваясь — как будто пролетаем сквозь знак.
                        .transition(.asymmetric(insertion: .identity, removal: .opacity.combined(with: .scale(scale: 1.12))))
                    }
                }
                .environment(\.streamRepository, repository)
                .environment(session)
                .environment(appDelegate.push)
                .tint(Palette.accent)
                .task { await session.restore(using: repository) }
                .onReceive(NotificationCenter.default.publisher(for: .followingChanged)) { _ in
                    Task { await session.loadFollowed(using: repository) }
                }
                // После входа привязываем iPhone к аккаунту, если уведомления уже разрешены.
                .task(id: session.viewer?.id) {
                    // Список отслеживаемых — чтобы «Отслеживать» на эфире сразу была верной.
                    await session.loadFollowed(using: repository)
                    guard session.viewer != nil else { return }
                    await appDelegate.push.activate(using: repository)
                    // Каналы, отмеченные в первом запуске до входа.
                    await PendingFollows.follow(PendingFollows.take(), using: repository)
                }
                .fullScreenCover(isPresented: $showsOnboarding) {
                    OnboardingView {
                        OnboardingStore.markDone()
                        showsOnboarding = false
                    }
                    .interactiveDismissDisabled()
                    // Окно поверх получает окружение отдельно: модификаторы выше действуют только на RootView.
                    .environment(\.streamRepository, repository)
                    .environment(session)
                    .environment(appDelegate.push)
                    .tint(Palette.accent)
                }
        }
        // Свернули приложение — отправляем накопленные события, пока система даёт время.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { Task { await Analytics.shared.flush() } }
        }
    }
}

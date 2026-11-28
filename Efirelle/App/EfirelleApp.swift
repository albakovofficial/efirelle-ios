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
                .overlay {
                    if showsLaunch {
                        LaunchAnimationView {
                            withAnimation(.easeOut(duration: 0.35)) { showsLaunch = false }
                            // Первый запуск — после заставки знакомим с приложением.
                            if OnboardingStore.isNeeded() { showsOnboarding = true }
                        }
                        .transition(.opacity)
                    }
                }
                .environment(\.streamRepository, repository)
                .environment(session)
                .environment(appDelegate.push)
                .tint(Palette.accent)
                .task { await session.restore(using: repository) }
                // После входа привязываем iPhone к аккаунту, если уведомления уже разрешены.
                .task(id: session.viewer?.id) {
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

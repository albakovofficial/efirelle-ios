import SwiftUI

/// Анимация запуска: знак иконки собирается на глазах — вырастает высокая полоска, за ней низкая,
/// загорается красная точка эфира и от неё расходится мягкая волна. Затем экран плавно растворяется,
/// а приложение под ним чуть приближается (см. `EfirelleApp`).
/// Пружины без отскока, чтобы движение было текучим; фон совпадает с экраном запуска — шва не видно.
/// С включённым «Уменьшением движения» знак просто появляется и исчезает.
struct LaunchAnimationView: View {
    let onFinish: () -> Void

    @State private var tall: CGFloat = 0
    @State private var short: CGFloat = 0
    @State private var dot: CGFloat = 0
    @State private var haloScale: CGFloat = 1
    @State private var haloOpacity: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            BrandMark(tall: tall, short: short, dot: dot, haloScale: haloScale, haloOpacity: haloOpacity)
                .frame(width: 92)
        }
        .task { await play() }
        .accessibilityHidden(true)
    }

    private func play() async {
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.3)) { (tall, short, dot) = (1, 1, 1) }
            try? await Task.sleep(for: .milliseconds(700))
            onFinish()
            return
        }
        // Короткая пауза: первый кадр совпадает с системным экраном запуска.
        try? await Task.sleep(for: .milliseconds(120))
        withAnimation(.spring(duration: 0.8, bounce: 0)) { tall = 1 }
        try? await Task.sleep(for: .milliseconds(200))
        withAnimation(.spring(duration: 0.8, bounce: 0)) { short = 1 }
        // Точка эфира загорается, пока низкая полоска ещё растёт, — так её дольше видно.
        try? await Task.sleep(for: .milliseconds(380))
        withAnimation(.spring(duration: 0.6, bounce: 0.2)) { dot = 1 }
        // Волна от точки: появляется сразу и за секунду расходится и тает.
        haloOpacity = 0.5
        try? await Task.sleep(for: .milliseconds(20))
        withAnimation(.easeOut(duration: 1.4)) {
            haloScale = 3.4
            haloOpacity = 0
        }
        try? await Task.sleep(for: .milliseconds(1000))
        onFinish()
    }
}

#Preview {
    LaunchAnimationView {}
}

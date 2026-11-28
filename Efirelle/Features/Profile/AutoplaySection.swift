import SwiftUI

/// Раздел «Автовоспроизведение» в профиле: играть ли эфиры в ленте без звука.
struct AutoplaySection: View {
    @AppStorage(AutoplayMode.storageKey) private var mode: AutoplayMode = .default

    var body: some View {
        Section {
            Picker("Эфиры в ленте", selection: $mode) {
                ForEach(AutoplayMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
        } header: {
            Text("Автовоспроизведение")
        } footer: {
            Text("Эфир в центре экрана играет без звука в лёгком качестве. В режиме энергосбережения и «Экономном режиме» трафика — не играет.")
        }
    }
}

import SwiftUI

@main
struct MeowMailApp: App {
    @State private var store = AppStore(demo: ProcessInfo.processInfo.arguments.contains("-demo"))
    @Environment(\.scenePhase) private var scenePhase

    init() {
        MeowFont.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .font(.mono(15))
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    while !Task.isCancelled {
                        await store.syncIfDue()
                        try? await Task.sleep(for: .seconds(AppStore.syncInterval))
                    }
                }
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 760)
        #endif
    }
}

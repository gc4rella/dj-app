import SwiftUI

@main
struct DJApp: App {
    var body: some Scene {
        WindowGroup {
            // Unit tests launch the app as their host. They build what they need themselves,
            // and starting real audio can hang on a machine without a sound device.
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
                RootView()
            }
        }
    }
}

private struct RootView: View {
    @StateObject private var app = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        DJView()
            .environmentObject(app)
            .onAppear {
                app.startAudioAndTicker()
                #if DEBUG
                app.autoloadIfRequested()
                #endif
            }
            .onChange(of: scenePhase) { _, phase in app.scenePhaseChanged(to: phase) }
            .preferredColorScheme(.dark)
    }
}

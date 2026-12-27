import SwiftUI

@main
struct DJApp: App {
    @StateObject private var app = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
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
}

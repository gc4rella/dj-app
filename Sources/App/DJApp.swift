import SwiftUI

@main
struct DJApp: App {
    @StateObject private var app = AppModel()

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
                .preferredColorScheme(.dark)
        }
    }
}

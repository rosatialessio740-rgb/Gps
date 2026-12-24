import SwiftUI

@main
struct GpsNavApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(model.settings.appearance.colorScheme)
                .onAppear {
                    model.start()
                }
        }
    }
}

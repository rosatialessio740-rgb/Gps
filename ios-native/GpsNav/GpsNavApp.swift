import SwiftUI

@main
struct GpsNavApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                RootView()
                    .toolbar(.hidden, for: .navigationBar)
            }
            .environmentObject(model)
            .preferredColorScheme(model.settings.appearance.colorScheme)
            .keyboardDoneToolbar()
            .onAppear {
                model.start()
            }
        }
    }
}

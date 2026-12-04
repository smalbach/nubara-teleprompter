import SwiftUI

@main
struct TeleprompterApp: App {
    var body: some Scene {
        WindowGroup("Rumbo Teleprompter") {
            ContentView()
                .frame(minWidth: 600, minHeight: 400)
        }
        .windowStyle(.hiddenTitleBar)
    }
}

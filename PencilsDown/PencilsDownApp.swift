import SwiftUI

@main
struct PencilsDownApp: App {
    var body: some Scene {
        MenuBarExtra("PencilsDown", systemImage: "pencil") {
            Button("Quit PencilsDown") { NSApp.terminate(nil) }
        }
    }
}

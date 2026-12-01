import SwiftUI

@main
struct PencilsDownApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            MenuLabel(model: model)
        }
        Settings {
            SettingsView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Only one copy runs. A copy launched from another path hands over to the running one and exits.
    func applicationWillFinishLaunching(_ notification: Notification) {
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0 != .current }
        guard let other = others.first, let url = other.bundleURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())  // sends it a reopen → menu pops
        exit(0)
    }

    /// Second launch (Finder, Spotlight, `open`) reaches the running copy here: pop the menu.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        // ponytail: MenuBarExtra exposes no API to open its menu; click its status button instead.
        for window in NSApp.windows where window.className.contains("StatusBarWindow") {
            if let button = window.contentView.flatMap(Self.findButton) { button.performClick(nil); break }
        }
        return false
    }

    private static func findButton(in view: NSView) -> NSButton? {
        if let b = view as? NSButton { return b }
        return view.subviews.lazy.compactMap(findButton).first
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        BreakController.isLocking ? .terminateCancel : .terminateNow
    }
}

private struct MenuLabel: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: model.icon)
            if let time = model.labelTime { Text(time) }
        }
    }
}

private struct MenuContent: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Text(model.statusLine)
        Divider()
        switch model.phase {
        case .waiting: Button("Start") { model.start() }
        case .working: Button("Pause…") { model.pause() }
        case .paused: Button("Resume") { model.resume() }
        case .onBreak: Button("Pause…") {}.disabled(true)
        }
        Button("Start break now") { model.startBreakNow() }.disabled(!canStartBreak)
        Button("Restart work timer") { model.start() }.disabled(isOnBreak)
        if !model.accessibilityTrusted {
            Divider()
            Button("Grant Accessibility for stronger lock…") { model.openAccessibilitySettings() }
        }
        Divider()
        Button("Settings…") {
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",")
        Button("Quit PencilsDown…") { model.quit() }.keyboardShortcut("q")
    }

    private var isOnBreak: Bool { model.phase == .onBreak }
    private var canStartBreak: Bool { model.phase == .working || model.phase == .paused }
}

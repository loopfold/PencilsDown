import AppKit
import ApplicationServices
import SwiftUI

/// Full-screen break lock: one window per display, presentation options, optional event tap.
final class BreakController {
    /// Read by AppDelegate to refuse ⌘Q / Quit while locked.
    static private(set) var isLocking = false

    private let state: BreakState
    private var windows: [NSWindow] = []
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var observers: [NSObjectProtocol] = []

    init(onStart: @escaping () -> Void, onEmergency: @escaping () -> Void) {
        state = BreakState(onStart: onStart, onEmergency: onEmergency)
    }

    /// Called every tick while on break or waiting for Start. Shows the lock on first call.
    func update(remaining: String, waiting: Bool) {
        state.remaining = remaining
        if waiting && (!state.waiting || !Self.isLocking) {  // newly reached the Start screen
            state.welcome = Self.randomLine(Pref.welcomeMessages) ?? "Break's over"
        }
        state.waiting = waiting
        if !Self.isLocking { lock() }
        if !NSApp.isActive { activate() }
    }

    func unlock() {
        guard Self.isLocking else { return }
        Self.isLocking = false
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        removeTap()
        NSApp.presentationOptions = []
        windows.forEach { $0.orderOut(nil) }
        windows = []
    }

    // MARK: Lock

    private func lock() {
        Self.isLocking = true
        let d = UserDefaults.standard
        state.prompt = d.bool(forKey: Pref.promptsOn) ? Self.randomLine(Pref.prompts) ?? "" : ""
        state.tint = Color(hex: d.string(forKey: Pref.breakColor) ?? "") ?? .green
        state.opacity = d.double(forKey: Pref.breakOpacity)
        state.holdSeconds = d.double(forKey: Pref.emergencyHold)
        state.phrase = d.bool(forKey: Pref.emergencyPhraseOn) ? d.string(forKey: Pref.emergencyPhrase) ?? "" : ""

        buildWindows()
        activate()
        installTap()

        let nc = NotificationCenter.default
        observers = [
            nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.buildWindows() }
            },
            nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.activate() }
            },
        ]
    }

    private static func randomLine(_ key: String) -> String? {
        (UserDefaults.standard.string(forKey: key) ?? "").split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.randomElement()
    }

    private func buildWindows() {
        windows.forEach { $0.orderOut(nil) }
        windows = NSScreen.screens.enumerated().map { index, screen in
            let w = KeyableWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            w.isOpaque = false
            w.backgroundColor = .clear
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: BreakView(state: state, isMain: index == 0))
            w.setFrame(screen.frame, display: true)
            w.orderFrontRegardless()
            return w
        }
        windows.first?.makeKey()
    }

    private func activate() {
        // ponytail: deprecated, but plain activate() can be refused for a background accessory app.
        NSApp.activate(ignoringOtherApps: true)
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching, .disableForceQuit,
                                     .disableSessionTermination, .disableHideApplication]
        windows.first?.makeKeyAndOrderFront(nil)
    }

    // MARK: Event tap (needs Accessibility; silently skipped without it)

    private func installTap() {
        guard tap == nil, AXIsProcessTrusted() else { return }
        // keyDown 10, keyUp 11, flagsChanged 12, systemDefined 14 (media/Mission Control keys),
        // gesture events 18–20, 29–31 (trackpad swipes to Spaces / Mission Control).
        let types: [UInt64] = [10, 11, 12, 14, 18, 19, 20, 29, 30, 31]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: breakTapCallback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return }
        tap = port
        tapSource = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    private func removeTap() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CFMachPortInvalidate(tap)
        self.tap = nil
        tapSource = nil
    }

    fileprivate func reenableTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }
}

/// Swallows shortcuts and system keys; lets plain typing (emergency phrase) and mouse through.
/// nonisolated: C callbacks can't be actor-isolated; it runs on the main run loop.
nonisolated private func breakTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                              refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        let address = UInt(bitPattern: refcon)  // plain integer crosses the isolation boundary
        MainActor.assumeIsolated {
            guard let ptr = UnsafeRawPointer(bitPattern: address) else { return }
            Unmanaged<BreakController>.fromOpaque(ptr).takeUnretainedValue().reenableTap()
        }
        return Unmanaged.passUnretained(event)
    }
    switch type.rawValue {
    case 10, 11:
        let flags = event.flags
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        let arrowKeys: Set<Int64> = [123, 124, 125, 126]
        // Mission Control, Launchpad, Dictation, Spotlight, Do Not Disturb, Globe
        let specialKeys: Set<Int64> = [160, 131, 176, 177, 178, 179]
        let swallow = flags.contains(.maskCommand) || flags.contains(.maskControl)
            || (flags.contains(.maskSecondaryFn) && !arrowKeys.contains(code))  // F-keys carry the fn flag
            || specialKeys.contains(code)
        return swallow ? nil : Unmanaged.passUnretained(event)
    case 12:
        return Unmanaged.passUnretained(event)  // modifier state changes must pass or typing breaks
    default:
        return nil  // system-defined keys and gestures
    }
}

private final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: Views

@Observable
private final class BreakState {
    var remaining = ""
    var waiting = false
    var prompt = ""
    var welcome = ""
    var tint = Color.green
    var opacity = 0.85
    var holdSeconds = 3.0
    var phrase = ""  // empty = no phrase step
    let onStart: () -> Void
    let onEmergency: () -> Void

    init(onStart: @escaping () -> Void, onEmergency: @escaping () -> Void) {
        self.onStart = onStart
        self.onEmergency = onEmergency
    }
}

private struct BreakView: View {
    let state: BreakState
    let isMain: Bool

    var body: some View {
        ZStack {
            state.tint.opacity(state.opacity).ignoresSafeArea()
            if isMain {
                VStack(spacing: 24) {
                    if state.waiting {
                        Text(state.welcome).font(.system(size: 56, weight: .bold))
                        Button { state.onStart() } label: {
                            Text("Start")
                                .font(.system(size: 40, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 72)
                                .padding(.vertical, 20)
                                .background(Color(red: 0.05, green: 0.38, blue: 0.16), in: .capsule)  // dark "go" green
                                .shadow(radius: 8, y: 4)
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.defaultAction)
                    } else {
                        Text(state.remaining)
                            .font(.system(size: 160, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        if !state.prompt.isEmpty { Text(state.prompt).font(.system(size: 32, weight: .medium)) }
                    }
                }
                .foregroundStyle(.white)

                if !state.waiting {
                    EmergencyButton(holdSeconds: state.holdSeconds, phrase: state.phrase, onUnlock: state.onEmergency)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(32)
                }
            }
        }
    }
}

private struct EmergencyButton: View {
    let holdSeconds: Double
    let phrase: String
    let onUnlock: () -> Void

    @State private var progress = 0.0
    @State private var askingPhrase = false
    @State private var typed = ""

    var body: some View {
        if askingPhrase {
            HStack {
                TextField("Type “\(phrase)”", text: $typed)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 260)
                    .onSubmit(checkPhrase)
                Button("Cancel") { askingPhrase = false; typed = "" }
            }
        } else {
            Text("Emergency")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.red, in: .capsule)
                .overlay {
                    Capsule().trim(from: 0, to: progress).stroke(.white, lineWidth: 3)
                }
                .onLongPressGesture(minimumDuration: holdSeconds, maximumDistance: 40) {
                    if phrase.isEmpty { onUnlock() } else { askingPhrase = true }
                } onPressingChanged: { pressing in
                    withAnimation(pressing ? .linear(duration: holdSeconds) : .easeOut(duration: 0.15)) {
                        progress = pressing ? 1 : 0
                    }
                }
        }
    }

    private func checkPhrase() {
        let norm = { (s: String) in s.trimmingCharacters(in: .whitespaces).lowercased() }
        if norm(typed) == norm(phrase) { onUnlock() }
    }
}

extension Color {
    /// "34C759" → Color. nil on bad input.
    init?(hex: String) {
        guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
        self.init(red: Double(v >> 16 & 0xFF) / 255, green: Double(v >> 8 & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

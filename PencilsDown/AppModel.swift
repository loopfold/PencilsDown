import AppKit
import ApplicationServices
import Observation

/// Glue: owns the engine, drives it once a second, routes events to sound/overlay/break UI.
/// Engine and clock are not observed; views see only the derived values below, set only when they change,
/// so the menu bar label doesn't re-render every second.
@Observable
final class AppModel {
    enum Phase { case working, paused, onBreak, waiting }

    private(set) var phase = Phase.working
    private(set) var icon = "pencil"
    private(set) var statusLine = ""
    private(set) var labelTime: String?  // nil unless "Show time in menu bar"

    @ObservationIgnored private var engine: TimerEngine
    @ObservationIgnored private var now: Double = 0
    @ObservationIgnored private var menuOpen = false  // rebuilding an open NSMenu misplaces the highlight

    @ObservationIgnored private let origin = ContinuousClock.now  // monotonic, keeps counting during sleep
    @ObservationIgnored private let overlay = OverlayController()
    @ObservationIgnored private let sounds = SoundPlayer()
    @ObservationIgnored private var breaks: BreakController!
    private(set) var accessibilityTrusted = AXIsProcessTrusted()

    init() {
        Pref.register()
        engine = TimerEngine(now: 0, config: Pref.cycleConfig())  // launch = fresh work period
        breaks = BreakController(onStart: { [weak self] in self?.start() },
                                 onEmergency: { [weak self] in self?.emergencyUnlock() })
        askForAccessibilityOnce()
        LoginItem.apply()
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.willSleep() }
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didWake() }
        }
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuOpen = true }
        }
        nc.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuOpen = false; self?.refresh() }
        }
        Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(100))
            }
        }
    }

    private func clock() -> Double { (ContinuousClock.now - origin) / .seconds(1) }

    private func tick() {
        now = clock()
        var idle = 0.0, suppressed = false
        if case .working = engine.state, idleRuleOn {
            idle = SystemMonitor.idleSeconds()
            if idle >= engine.config.breakLength { suppressed = SystemMonitor.displaySleepBlocked() }
        }
        handle(engine.tick(now: now, idleSeconds: idle, idleSuppressed: suppressed))
        refresh()
    }

    private var idleRuleOn: Bool { UserDefaults.standard.bool(forKey: Pref.idleCountsAsBreak) }

    private func willSleep() {
        engine.willSleep(now: clock())
    }

    private func didWake() {
        handle(engine.didWake(now: clock(), countAsBreak: idleRuleOn))
        tick()
    }

    private func handle(_ events: [EngineEvent]) {
        for event in events {
            switch event {
            case .warning1, .warning2: sounds.play(.warning)
            case .finalTick: sounds.play(.tick)
            case .breakStarted: break  // refresh() shows the lock
            case .awaitingStart(let playSound): if playSound { sounds.play(.end) }
            }
        }
    }

    private func refresh() {
        let urgency = engine.urgency(now: now)
        let warningsOnly = UserDefaults.standard.bool(forKey: Pref.overlayWarningsOnly)
        let visible = if case .working = engine.state { !warningsOnly || urgency != .normal } else { false }
        overlay.update(text: Self.mmss(remaining), urgency: urgency, visible: visible,
                       opacity: UserDefaults.standard.double(forKey: Pref.overlayOpacity),
                       fontSize: UserDefaults.standard.double(forKey: Pref.overlayFontSize))
        switch engine.state {
        case .onBreak: breaks.update(remaining: Self.mmss(remaining), waiting: false)
        case .waitingForStart: breaks.update(remaining: "", waiting: true)
        case .working, .paused: breaks.unlock()
        }
        let left = Self.mmss(remaining)
        let showTime = UserDefaults.standard.bool(forKey: Pref.showTimeInMenuBar)
        switch engine.state {
        case .working:
            update(\.phase, .working)
            update(\.icon, urgency == .normal ? "pencil" : "exclamationmark.circle")
            update(\.statusLine, "Working, \(left) left")
            update(\.labelTime, showTime ? left : nil)
        case .onBreak:
            update(\.phase, .onBreak)
            update(\.icon, "cup.and.saucer")
            update(\.statusLine, "On break, \(left) left")
            update(\.labelTime, showTime ? left : nil)
        case .paused:
            update(\.phase, .paused)
            update(\.icon, "pause.circle")
            update(\.statusLine, "Paused")
            update(\.labelTime, nil)
        case .waitingForStart:
            update(\.phase, .waiting)
            update(\.icon, "cup.and.saucer")
            update(\.statusLine, "Waiting for Start")
            update(\.labelTime, nil)
        }
        if Int(now) % 5 == 0 { update(\.accessibilityTrusted, AXIsProcessTrusted()) }
    }

    /// Assign only on change: every @Observable set notifies views, even with an equal value.
    /// Menu-only values stay frozen while the menu is open.
    private func update<T: Equatable>(_ key: ReferenceWritableKeyPath<AppModel, T>, _ value: T) {
        if menuOpen && (key == \AppModel.statusLine || key == \AppModel.phase) { return }
        if self[keyPath: key] != value { self[keyPath: key] = value }
    }

    // MARK: Menu actions

    func start() {
        engine.startWork(now: clock(), config: Pref.cycleConfig())
        tick()
    }

    func pause() {
        guard confirm("Pause the timer?", action: "Pause") else { return }
        engine.pause(now: clock())
        tick()
    }

    func resume() {
        engine.resume(now: clock())
        tick()
    }

    func startBreakNow() {
        handle(engine.startBreakNow(now: clock()))
        tick()
    }

    func emergencyUnlock() {
        engine.emergencyUnlock(now: clock(), config: Pref.cycleConfig())
        tick()
    }

    func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// System prompt once at first launch; afterwards only the menu item nags.
    private func askForAccessibilityOnce() {
        let key = "askedAccessibility"
        guard !accessibilityTrusted, !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    func quit() {
        guard confirm("Quit PencilsDown?", action: "Quit") else { return }
        NSApp.terminate(nil)
    }

    /// Cancel is the default (Return) button, so confirming takes a deliberate second click.
    private func confirm(_ title: String, action: String) -> Bool {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: action)
        return alert.runModal() == .alertSecondButtonReturn
    }

    // MARK: Display

    private var remaining: Double { engine.remaining(now: now) }

    static func mmss(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.up))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

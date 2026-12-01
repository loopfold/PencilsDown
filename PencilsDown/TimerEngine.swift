import Foundation

/// Times for one work+break cycle. Snapshotted at cycle start so settings changes apply next cycle.
struct CycleConfig: Equatable {
    var work: Double = 50 * 60
    var breakLength: Double = 10 * 60
    var warning1: Double? = 5 * 60
    var warning2: Double? = 2 * 60
    var finalCountdown: Double? = 10
}

enum EngineEvent: Equatable {
    case warning1, warning2, finalTick, breakStarted
    /// Break screen should show Start. `playSound` is false when reached via idle/sleep.
    case awaitingStart(playSound: Bool)
}

enum Urgency: Equatable { case normal, amber, red, final }

/// Pure state machine. `now` is monotonic seconds (ContinuousClock in the app, fake values in tests).
struct TimerEngine {
    enum State: Equatable {
        case working(endsAt: Double)
        case paused(remaining: Double)
        case onBreak(endsAt: Double)
        case waitingForStart
    }

    private enum Warning { case first, second }

    private(set) var state: State = .waitingForStart
    private(set) var config = CycleConfig()
    private var done: Set<Warning> = []   // fired or skipped this cycle
    private var fired: Set<Warning> = []  // drives colour
    private var lastFinalSecond: Int?
    private var sleptAt: Double?

    init(now: Double, config: CycleConfig) {
        startWork(now: now, config: config)
    }

    // MARK: Queries

    func remaining(now: Double) -> Double {
        switch state {
        case .working(let endsAt), .onBreak(let endsAt): max(0, endsAt - now)
        case .paused(let r): r
        case .waitingForStart: 0
        }
    }

    func urgency(now: Double) -> Urgency {
        guard case .working = state else { return .normal }
        if let f = config.finalCountdown, remaining(now: now) <= f { return .final }
        if fired.contains(.second) { return .red }
        if fired.contains(.first) { return .amber }
        return .normal
    }

    // MARK: Actions

    /// Start (from waiting), Restart work timer, and post-emergency all begin a fresh cycle.
    mutating func startWork(now: Double, config: CycleConfig) {
        self.config = config
        state = .working(endsAt: now + config.work)
        fired = []
        lastFinalSecond = nil
        // A warning whose threshold is >= the work period is skipped.
        done = []
        if (config.warning1 ?? .infinity) >= config.work { done.insert(.first) }
        if (config.warning2 ?? .infinity) >= config.work { done.insert(.second) }
    }

    @discardableResult
    mutating func pause(now: Double) -> Bool {
        guard case .working(let endsAt) = state else { return false }
        state = .paused(remaining: max(0, endsAt - now))
        return true
    }

    mutating func resume(now: Double) {
        guard case .paused(let r) = state else { return }
        state = .working(endsAt: now + r)
    }

    mutating func startBreakNow(now: Double) -> [EngineEvent] {
        switch state {
        case .working, .paused:
            state = .onBreak(endsAt: now + config.breakLength)
            return [.breakStarted]
        default:
            return []
        }
    }

    mutating func emergencyUnlock(now: Double, config: CycleConfig) {
        switch state {
        case .onBreak, .waitingForStart: startWork(now: now, config: config)
        default: break
        }
    }

    // MARK: Clock / system input

    /// Called every second. `idleSeconds` = time since last user input.
    /// `idleSuppressed` = something (video) is holding the display awake.
    mutating func tick(now: Double, idleSeconds: Double = 0, idleSuppressed: Bool = false) -> [EngineEvent] {
        switch state {
        case .working(let endsAt):
            if !idleSuppressed && idleSeconds >= config.breakLength {
                state = .waitingForStart
                return [.awaitingStart(playSound: false)]
            }
            let remaining = endsAt - now
            if remaining <= 0 {
                state = .onBreak(endsAt: now + config.breakLength)
                return [.breakStarted]
            }
            var events: [EngineEvent] = []
            // Most urgent first; firing it silently consumes the earlier one (only the latest fires after a wake).
            if !done.contains(.second), let w = config.warning2, remaining <= w {
                done.formUnion([.first, .second]); fired.formUnion([.first, .second])
                events.append(.warning2)
            } else if !done.contains(.first), let w = config.warning1, remaining <= w {
                done.insert(.first); fired.insert(.first)
                events.append(.warning1)
            }
            if let f = config.finalCountdown, remaining <= f {
                let second = Int(remaining.rounded(.up))
                if second != lastFinalSecond {
                    lastFinalSecond = second
                    events.append(.finalTick)
                }
            }
            return events

        case .onBreak(let endsAt):
            guard now >= endsAt else { return [] }
            state = .waitingForStart
            return [.awaitingStart(playSound: true)]

        case .paused, .waitingForStart:
            return []
        }
    }

    mutating func willSleep(now: Double) {
        sleptAt = now
    }

    /// Sleep counts as idle. Work: frozen during short sleep, reset after long sleep
    /// (only if `countAsBreak`, the "Count idle time as a break" setting). Break: keeps counting.
    mutating func didWake(now: Double, countAsBreak: Bool = true) -> [EngineEvent] {
        guard let sleptAt else { return [] }
        self.sleptAt = nil
        let slept = now - sleptAt
        switch state {
        case .working(let endsAt):
            if countAsBreak && slept >= config.breakLength {
                state = .waitingForStart
                return [.awaitingStart(playSound: false)]
            }
            state = .working(endsAt: now + max(0, endsAt - sleptAt))
            return []
        case .onBreak(let endsAt):
            guard now >= endsAt else { return [] }
            state = .waitingForStart
            return [.awaitingStart(playSound: false)]
        case .paused, .waitingForStart:
            return []
        }
    }
}

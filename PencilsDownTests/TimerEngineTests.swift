import Testing

/// Work 10 min, break 2 min, warnings at 5 min / 2 min, final 10 s.
private let cfg = CycleConfig(work: 600, breakLength: 120, warning1: 300, warning2: 120, finalCountdown: 10)

/// Ticks every second from `from` to `to` inclusive, collecting (time, event).
private func run(_ e: inout TimerEngine, from: Int, to: Int) -> [(Int, EngineEvent)] {
    var out: [(Int, EngineEvent)] = []
    for t in from...to { for ev in e.tick(now: Double(t)) { out.append((t, ev)) } }
    return out
}

@Test func fullCycleFiresEachEventOnceAtTheRightSecond() {
    var e = TimerEngine(now: 0, config: cfg)
    let events = run(&e, from: 1, to: 600 + 120)
    #expect(events.filter { $0.1 == .warning1 }.map(\.0) == [300])
    #expect(events.filter { $0.1 == .warning2 }.map(\.0) == [480])
    #expect(events.filter { $0.1 == .finalTick }.map(\.0) == Array(590...599))
    #expect(events.filter { $0.1 == .breakStarted }.map(\.0) == [600])
    #expect(events.filter { $0.1 == .awaitingStart(playSound: true) }.map(\.0) == [720])
    #expect(e.state == .waitingForStart)
    // Stays waiting until Start.
    #expect(run(&e, from: 721, to: 2000).isEmpty)
    e.startWork(now: 2000, config: cfg)
    #expect(e.state == .working(endsAt: 2600))
}

@Test func urgencyFollowsWarnings() {
    var e = TimerEngine(now: 0, config: cfg)
    _ = run(&e, from: 1, to: 299); #expect(e.urgency(now: 299) == .normal)
    _ = run(&e, from: 300, to: 300); #expect(e.urgency(now: 300) == .amber)
    _ = run(&e, from: 301, to: 480); #expect(e.urgency(now: 480) == .red)
    _ = run(&e, from: 481, to: 590); #expect(e.urgency(now: 590) == .final)
}

@Test func warningsLongerThanWorkPeriodAreSkipped() {
    let short = CycleConfig(work: 120, breakLength: 60, warning1: 300, warning2: 120, finalCountdown: 10)
    var e = TimerEngine(now: 0, config: short)
    let events = run(&e, from: 1, to: 120).map(\.1)
    #expect(!events.contains(.warning1))
    #expect(!events.contains(.warning2))
    #expect(events.contains(.breakStarted))
}

@Test func offWarningsNeverFire() {
    let off = CycleConfig(work: 600, breakLength: 60, warning1: nil, warning2: nil, finalCountdown: nil)
    var e = TimerEngine(now: 0, config: off)
    #expect(run(&e, from: 1, to: 599).isEmpty)
}

@Test func jumpingPastBothWarningsFiresOnlyTheLatest() {
    var e = TimerEngine(now: 0, config: cfg)
    #expect(e.tick(now: 500) == [.warning2])
    #expect(e.tick(now: 501) == [])
}

@Test func pauseFreezesAndResumeContinues() {
    var e = TimerEngine(now: 0, config: cfg)
    let paused = e.pause(now: 100)
    #expect(paused)
    #expect(e.tick(now: 10_000) == [])
    #expect(e.remaining(now: 10_000) == 500)
    e.resume(now: 10_000)
    #expect(e.state == .working(endsAt: 10_500))
}

@Test func pauseNotAllowedDuringBreak() {
    var e = TimerEngine(now: 0, config: cfg)
    #expect(e.startBreakNow(now: 10) == [.breakStarted])
    let paused = e.pause(now: 20)
    #expect(!paused)
    #expect(e.state == .onBreak(endsAt: 130))
}

@Test func emergencyUnlockStartsNewWorkPeriod() {
    var e = TimerEngine(now: 0, config: cfg)
    _ = e.startBreakNow(now: 10)
    let newCfg = CycleConfig(work: 60, breakLength: 30)
    e.emergencyUnlock(now: 50, config: newCfg)
    #expect(e.state == .working(endsAt: 110))
    #expect(e.config == newCfg)
}

@Test func settingsChangeAppliesNextCycleOnly() {
    var e = TimerEngine(now: 0, config: cfg)
    // App holds new settings but engine keeps the snapshot until startWork.
    #expect(e.tick(now: 600) == [.breakStarted])
    #expect(e.state == .onBreak(endsAt: 720))
}

@Test func idleForBreakLengthWaitsForStart() {
    var e = TimerEngine(now: 0, config: cfg)
    #expect(e.tick(now: 200, idleSeconds: 119) == [])
    #expect(e.tick(now: 201, idleSeconds: 120) == [.awaitingStart(playSound: false)])
    #expect(e.state == .waitingForStart)
}

@Test func idleIgnoredWhenSuppressedOrPaused() {
    var e = TimerEngine(now: 0, config: cfg)
    #expect(e.tick(now: 200, idleSeconds: 500, idleSuppressed: true) == [])
    e.pause(now: 200)
    #expect(e.tick(now: 300, idleSeconds: 500) == [])
    #expect(e.state == .paused(remaining: 400))
}

@Test func shortSleepFreezesWorkTimer() {
    var e = TimerEngine(now: 0, config: cfg)
    e.willSleep(now: 100)
    #expect(e.didWake(now: 160) == [])
    #expect(e.remaining(now: 160) == 500)
}

@Test func longSleepWaitsForStart() {
    var e = TimerEngine(now: 0, config: cfg)
    e.willSleep(now: 100)
    #expect(e.didWake(now: 220) == [.awaitingStart(playSound: false)])
    #expect(e.state == .waitingForStart)
}

@Test func longSleepJustFreezesWhenIdleRuleOff() {
    var e = TimerEngine(now: 0, config: cfg)
    e.willSleep(now: 100)
    #expect(e.didWake(now: 10_000, countAsBreak: false) == [])
    #expect(e.remaining(now: 10_000) == 500)
}

@Test func wakeDuringBreak() {
    var e = TimerEngine(now: 0, config: cfg)
    _ = e.startBreakNow(now: 0)          // ends at 120
    e.willSleep(now: 10)
    #expect(e.didWake(now: 50) == [])     // time left: overlay continues
    #expect(e.remaining(now: 50) == 70)
    e.willSleep(now: 60)
    #expect(e.didWake(now: 500) == [.awaitingStart(playSound: false)]) // passed: Start screen, no sound
}

@Test func warningsFireOncePerCycleAcrossWake() {
    var e = TimerEngine(now: 0, config: cfg)
    #expect(e.tick(now: 300) == [.warning1])
    e.willSleep(now: 301)
    _ = e.didWake(now: 331)               // short sleep, remaining stays 299
    #expect(e.tick(now: 332) == [])
}

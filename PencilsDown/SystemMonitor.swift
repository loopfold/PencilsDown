import AppKit
import IOKit.pwr_mgt

/// System facts the timer needs. Sleep/wake and display changes are plain notifications wired in AppModel/BreakController.
enum SystemMonitor {
    /// Seconds since the last keyboard/mouse/trackpad input. No permission needed.
    static func idleSeconds() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)  // kCGAnyInputEventType
    }

    /// True while some app (e.g. a video player) keeps the display awake, so no input ≠ away.
    static func displaySleepBlocked() -> Bool {
        var status: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&status) == kIOReturnSuccess,
              let dict = status?.takeRetainedValue() as? [String: Int]
        else { return false }
        return (dict["PreventUserIdleDisplaySleep"] ?? 0) > 0
    }
}

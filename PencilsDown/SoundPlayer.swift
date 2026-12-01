import AppKit

enum SoundKind {
    case warning, tick, end

    var key: String {
        switch self {
        case .warning: Pref.warningSound
        case .tick: Pref.tickSound
        case .end: Pref.endSound
        }
    }
}

/// NSSound plays both system sounds and any audio file, so no AVAudioPlayer.
final class SoundPlayer {
    static let systemSounds: [String] = ((try? FileManager.default.contentsOfDirectory(atPath: "/System/Library/Sounds")) ?? [])
        .map { ($0 as NSString).deletingPathExtension }
        .sorted()

    private var playing: [SoundKind: NSSound] = [:]  // keeps each sound alive while it plays

    func play(_ kind: SoundKind) {
        guard !UserDefaults.standard.bool(forKey: Pref.muted) else { return }
        preview(kind)
    }

    /// Test button: plays even when muted.
    func preview(_ kind: SoundKind) {
        let name = UserDefaults.standard.string(forKey: kind.key) ?? ""
        let sound = name.hasPrefix("/")
            ? NSSound(contentsOf: URL(fileURLWithPath: name), byReference: true)
            : NSSound(named: name)?.copy() as? NSSound
        sound?.volume = Float(UserDefaults.standard.double(forKey: Pref.volume))
        playing[kind]?.stop()
        playing[kind] = sound
        sound?.play()
    }
}

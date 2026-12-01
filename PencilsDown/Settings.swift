import ServiceManagement
import SwiftUI

/// UserDefaults keys + defaults. Registered at launch, so `@AppStorage` and `UserDefaults` reads agree.
enum Pref {
    static let work = "workMinutes"
    static let breakLength = "breakMinutes"
    static let warning1 = "warning1Minutes"      // 0 = off
    static let warning2 = "warning2Minutes"      // 0 = off
    static let finalCountdown = "finalSeconds"   // 0 = off
    static let warningSound = "warningSound"     // system sound name or absolute file path
    static let tickSound = "tickSound"
    static let endSound = "endSound"
    static let volume = "volume"
    static let muted = "muted"
    static let overlayWarningsOnly = "overlayWarningsOnly"
    static let overlayOpacity = "overlayOpacity"
    static let overlayFontSize = "overlayFontSize"
    static let breakOpacity = "breakOpacity"
    static let breakColor = "breakColorHex"
    static let prompts = "prompts"               // newline-separated
    static let promptsOn = "promptsOn"
    static let welcomeMessages = "welcomeMessages"  // newline-separated, shown above Start
    static let emergencyHold = "emergencyHoldSeconds"
    static let emergencyPhraseOn = "emergencyPhraseOn"
    static let emergencyPhrase = "emergencyPhrase"
    static let idleCountsAsBreak = "idleCountsAsBreak"
    static let launchAtLogin = "launchAtLogin"
    static let showTimeInMenuBar = "showTimeInMenuBar"

    static let defaults: [String: Any] = [
        work: 50, breakLength: 10, warning1: 2, warning2: 1, finalCountdown: 20,
        warningSound: "Blow", tickSound: "Tink", endSound: "Purr",
        volume: 0.7, muted: false,
        overlayWarningsOnly: false, overlayOpacity: 0.4, overlayFontSize: 20.0,
        breakOpacity: 0.85, breakColor: "34C759",
        prompts: """
            Stand up and stretch
            Look at something 20 m away
            Drink a glass of water
            Walk around the room
            Roll your shoulders and neck
            """,
        promptsOn: true,
        welcomeMessages: """
            Let's get back into it
            Welcome back
            Fresh start, let's go
            Ready when you are
            """,
        emergencyHold: 3.0, emergencyPhraseOn: false, emergencyPhrase: "I need the computer",
        idleCountsAsBreak: true, launchAtLogin: true, showTimeInMenuBar: false,
    ]

    static func register() { UserDefaults.standard.register(defaults: defaults) }

    static func restoreDefaults() {
        defaults.keys.forEach(UserDefaults.standard.removeObject(forKey:))
        LoginItem.apply()
    }

    /// Validated snapshot of the timing settings for a new cycle.
    static func cycleConfig() -> CycleConfig {
        let d = UserDefaults.standard
        func int(_ key: String, _ r: ClosedRange<Int>) -> Int { min(max(d.integer(forKey: key), r.lowerBound), r.upperBound) }
        let w1 = int(warning1, 0...30), w2 = int(warning2, 0...30), f = int(finalCountdown, 0...30)
        return CycleConfig(
            work: Double(int(work, 1...180)) * 60,
            breakLength: Double(int(breakLength, 1...60)) * 60,
            warning1: w1 > 0 ? Double(w1) * 60 : nil,
            warning2: w2 > 0 && (w1 == 0 || w2 < w1) ? Double(w2) * 60 : nil,
            finalCountdown: f >= 3 ? Double(f) : nil
        )
    }
}

struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("Timer", systemImage: "timer") { TimerTab() }
            Tab("Sounds", systemImage: "speaker.wave.2") { SoundsTab() }
            Tab("Appearance", systemImage: "paintpalette") { AppearanceTab() }
            Tab("Break", systemImage: "cup.and.saucer") { BreakTab() }
        }
        .frame(width: 500)
    }
}

private struct TimerTab: View {
    @AppStorage(Pref.work) private var work = 50
    @AppStorage(Pref.breakLength) private var breakLength = 10
    @AppStorage(Pref.warning1) private var warning1 = 2
    @AppStorage(Pref.warning2) private var warning2 = 1
    @AppStorage(Pref.finalCountdown) private var finalCountdown = 20
    @AppStorage(Pref.idleCountsAsBreak) private var idleCountsAsBreak = true
    @AppStorage(Pref.launchAtLogin) private var launchAtLogin = true

    var body: some View {
        Form {
            Section {
                NumberRow(title: "Work period", value: $work, range: 1...180, unit: "min")
                NumberRow(title: "Break period", value: $breakLength, range: 1...60, unit: "min")
                NumberRow(title: "First warning", value: $warning1, range: 0...30, unit: "min before")
                NumberRow(title: "Second warning", value: $warning2,
                          range: 0...(warning1 > 0 ? max(0, warning1 - 1) : 30), unit: "min before")
                NumberRow(title: "Final countdown", value: finalBinding, range: 0...30, unit: "s")
            } footer: {
                Text("0 = Off. Changes apply from the next cycle.").foregroundStyle(.secondary)
            }
            .onChange(of: warning1) { if warning1 > 0 && warning2 >= warning1 { warning2 = warning1 - 1 } }

            Section {
                Toggle("Count idle time as a break", isOn: $idleCountsAsBreak)
                Toggle("Start at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { LoginItem.apply() }
            }

            Section {
                Button("Restore Defaults") { Pref.restoreDefaults() }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Final countdown is Off or 3–30 s: stepping into 1–2 jumps across the gap.
    private var finalBinding: Binding<Int> {
        Binding(get: { finalCountdown }, set: { new in
            finalCountdown = (1...2).contains(new) ? (finalCountdown == 0 ? 3 : 0) : new
        })
    }
}

private struct SoundsTab: View {
    @AppStorage(Pref.warningSound) private var warningSound = "Blow"
    @AppStorage(Pref.tickSound) private var tickSound = "Tink"
    @AppStorage(Pref.endSound) private var endSound = "Purr"
    @AppStorage(Pref.volume) private var volume = 0.7
    @AppStorage(Pref.muted) private var muted = false

    private let sounds = SoundPlayer()

    var body: some View {
        Form {
            Section {
                soundRow("Warning", $warningSound, .warning)
                soundRow("Tick", $tickSound, .tick)
                soundRow("Break end", $endSound, .end)
            }
            Section {
                Slider(value: $volume, in: 0...1) { Text("Volume") }
                Toggle("Mute all sounds", isOn: $muted)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func soundRow(_ title: String, _ selection: Binding<String>, _ kind: SoundKind) -> some View {
        HStack {
            Picker(title, selection: selection) {
                ForEach(SoundPlayer.systemSounds, id: \.self) { Text($0).tag($0) }
                if selection.wrappedValue.hasPrefix("/") {  // custom file
                    Divider()
                    Text((selection.wrappedValue as NSString).lastPathComponent).tag(selection.wrappedValue)
                }
            }
            Button("File…") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.audio]
                if panel.runModal() == .OK, let url = panel.url { selection.wrappedValue = url.path }
            }
            Button("Test") { sounds.preview(kind) }
        }
    }
}

private struct AppearanceTab: View {
    @AppStorage(Pref.overlayWarningsOnly) private var warningsOnly = false
    @AppStorage(Pref.overlayOpacity) private var overlayOpacity = 0.4
    @AppStorage(Pref.overlayFontSize) private var overlayFontSize = 20.0
    @AppStorage(Pref.showTimeInMenuBar) private var showTime = false
    @AppStorage(Pref.breakOpacity) private var breakOpacity = 0.85
    @AppStorage(Pref.breakColor) private var breakColor = "34C759"

    var body: some View {
        Form {
            Section("Countdown overlay") {
                Picker("Show overlay", selection: $warningsOnly) {
                    Text("Always").tag(false)
                    Text("Warnings only").tag(true)
                }
                Picker("Text size", selection: $overlayFontSize) {
                    Text("Small").tag(13.0)
                    Text("Medium").tag(16.0)
                    Text("Large").tag(20.0)
                    Text("Extra large").tag(26.0)
                }
                Slider(value: $overlayOpacity, in: 0.2...1) { Text("Opacity") }
                Toggle("Show time in menu bar", isOn: $showTime)
            }
            Section("Break screen") {
                ColorPicker("Tint colour", selection: Binding(
                    get: { Color(hex: breakColor) ?? .green },
                    set: { breakColor = $0.hex }
                ), supportsOpacity: false)
                Slider(value: $breakOpacity, in: 0.4...1) { Text("Tint opacity") }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct BreakTab: View {
    @AppStorage(Pref.promptsOn) private var promptsOn = true
    @AppStorage(Pref.prompts) private var prompts = ""
    @AppStorage(Pref.welcomeMessages) private var welcome = ""
    @AppStorage(Pref.emergencyHold) private var hold = 3.0
    @AppStorage(Pref.emergencyPhraseOn) private var phraseOn = false
    @AppStorage(Pref.emergencyPhrase) private var phrase = "I need the computer"

    var body: some View {
        Form {
            Section {
                Toggle("Show a prompt on the break screen", isOn: $promptsOn)
                TextEditor(text: $prompts)
                    .font(.body)
                    .frame(height: 110)
                    .disabled(!promptsOn)
            } header: { Text("Break prompts") } footer: {
                Text("One per line. One is picked at random each break.").foregroundStyle(.secondary)
            }
            Section {
                TextEditor(text: $welcome)
                    .font(.body)
                    .frame(height: 90)
            } header: { Text("Welcome back messages") } footer: {
                Text("One per line. Shown above the Start button when the break ends.").foregroundStyle(.secondary)
            }
            Section("Emergency unlock") {
                LabeledContent("Hold time") {
                    Stepper("\(Int(hold)) s", value: $hold, in: 0...10, step: 1)
                }
                Toggle("Also type a phrase", isOn: $phraseOn)
                TextField("Phrase", text: $phrase).disabled(!phraseOn)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct NumberRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let unit: String

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(title, value: $value, format: .number)
                    .labelsHidden().frame(width: 48).multilineTextAlignment(.trailing)
                Stepper(title, value: $value, in: range).labelsHidden()
                Text(value == 0 ? "Off" : unit).foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
            }
        }
        .onChange(of: value) { value = min(max(value, range.lowerBound), range.upperBound) }
        .onChange(of: range) { value = min(max(value, range.lowerBound), range.upperBound) }
    }
}

/// Start at login via SMAppService. Registers whatever copy of the app is running.
enum LoginItem {
    static func apply() {
        let service = SMAppService.mainApp
        let want = UserDefaults.standard.bool(forKey: Pref.launchAtLogin)
        if want && service.status != .enabled { try? service.register() }
        if !want && service.status == .enabled { try? service.unregister() }
    }
}

extension Color {
    /// Color → "RRGGBB" (sRGB).
    var hex: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .systemGreen
        return String(format: "%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}

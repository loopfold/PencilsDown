// Renders README screenshots from the app's real SwiftUI views, offscreen.
// No screen recording permission needed and nothing locks the screen.
//
// Run from the repo root:
//   swiftc -O -swift-version 6 -default-isolation MainActor -o build.noindex/screenshots \
//     scripts/screenshots/main.swift PencilsDown/{BreakController,OverlayController,Settings,SoundPlayer,TimerEngine}.swift \
//     && build.noindex/screenshots docs/screenshots
//
// Uses the app's built-in defaults (not your saved settings): the tool runs under its own defaults domain.
import AppKit
import SwiftUI

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "docs/screenshots"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)  // must be activatable: controls only draw their accent colour in a key window
NSApp.appearance = NSAppearance(named: .aqua)
Pref.register()

/// Stand-in desktop so the translucent break tint has something to show through.
struct Desktop: View {
    var windows = true
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.33, blue: 0.62), Color(red: 0.45, green: 0.30, blue: 0.62),
                                    Color(red: 0.85, green: 0.50, blue: 0.42)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            // A couple of faint "windows" so it reads as a desktop.
            if windows {
            RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.9))
                .frame(width: 620, height: 400).offset(x: -260, y: -60).shadow(radius: 20)
            RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.85))
                .frame(width: 520, height: 340).offset(x: 300, y: 120).shadow(radius: 20)
            }
        }
    }
}

/// Pure SwiftUI content: ImageRenderer.
func render<V: View>(_ view: V, _ name: String, scale: CGFloat = 1) {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    guard let cg = renderer.cgImage else { fatalError("render failed: \(name)") }
    write(NSBitmapImageRep(cgImage: cg), name)
}

/// Views with AppKit-backed controls (Form, Picker, Slider): draw a real NSHostingView.
func snapshot<V: View>(_ view: V, _ name: String, width: CGFloat) {
    let host = NSHostingView(rootView: view.frame(width: width).environment(\.controlActiveState, .key))
    host.appearance = NSAppearance(named: .aqua)
    let size = host.fittingSize
    let window = KeyWindow(contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),  // off-screen
                           styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    window.makeKeyAndOrderFront(nil)
    NSApp.activate()
    window.backgroundColor = .windowBackgroundColor
    host.frame = CGRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))  // let SwiftUI finish its first pass
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
    write(rep, name)
    window.orderOut(nil)
}

final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }

func write(_ rep: NSBitmapImageRep, _ name: String) {
    let path = "\(outDir)/\(name).png"
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("wrote \(path) (\(rep.pixelsWide)×\(rep.pixelsHigh))")
}

let screen = CGSize(width: 1440, height: 900)

// 1. Break in progress.
let onBreak = BreakState(onStart: {}, onEmergency: {})
onBreak.remaining = "07:42"
onBreak.prompt = "Stand up and stretch"
onBreak.tint = Color(hex: UserDefaults.standard.string(forKey: Pref.breakColor) ?? "") ?? .green
onBreak.opacity = UserDefaults.standard.double(forKey: Pref.breakOpacity)
render(ZStack { Desktop(); BreakView(state: onBreak, isMain: true) }.frame(width: screen.width, height: screen.height),
       "break")

// 2. Break over, waiting for Start.
let waiting = BreakState(onStart: {}, onEmergency: {})
waiting.waiting = true
waiting.welcome = "Let's get back into it"
waiting.tint = onBreak.tint
waiting.opacity = onBreak.opacity
render(ZStack { Desktop(); BreakView(state: waiting, isMain: true) }.frame(width: screen.width, height: screen.height),
       "start")

// 3. Corner countdown through a work period.
let size = UserDefaults.standard.double(forKey: Pref.overlayFontSize)
let opacity = UserDefaults.standard.double(forKey: Pref.overlayOpacity)
func stage(_ caption: String, _ text: String, _ urgency: Urgency) -> some View {
    VStack(spacing: 14) {
        OverlayView(text: text, urgency: urgency, fontSize: size)
            .opacity(urgency == .final ? max(opacity, 0.9) : opacity)
            .fixedSize()
            .frame(height: size * 3 * 1.6)
        Text(caption).font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
    }
    .frame(width: urgency == .final ? 480 : 240)
}
render(
    HStack(spacing: 0) {
        stage("Working", "38:12", .normal)
        stage("First warning", "01:58", .amber)
        stage("Second warning", "00:57", .red)
        stage("Final seconds", "00:09", .final)
    }
    .padding(.vertical, 28)
    .background(Desktop(windows: false)),
    "countdown", scale: 2)

// 4. Settings tabs.
snapshot(TimerTab(), "settings-timer", width: 500)
snapshot(SoundsTab(), "settings-sounds", width: 500)
snapshot(AppearanceTab(), "settings-appearance", width: 500)
snapshot(BreakTab(), "settings-break", width: 500)

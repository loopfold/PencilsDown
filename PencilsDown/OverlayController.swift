import AppKit
import SwiftUI

/// Click-through corner countdown that floats over everything, on every Space.
final class OverlayController {
    private let host = NSHostingView(rootView: OverlayView(text: "", urgency: .normal, fontSize: 16))
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: true)
    private var shown: (text: String, urgency: Urgency, screen: NSRect, fontSize: Double)?

    init() {
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.contentView = host
    }

    func update(text: String, urgency: Urgency, visible: Bool, opacity: Double, fontSize: Double) {
        guard visible, let screen = NSScreen.screens.first else {  // screens[0] = menu-bar display
            panel.orderOut(nil)
            return
        }
        let area = screen.visibleFrame  // below the menu bar
        panel.alphaValue = urgency == .final ? max(opacity, 0.9) : opacity
        if let shown, shown.text == text, shown.urgency == urgency, shown.screen == area,
           shown.fontSize == fontSize, panel.isVisible { return }
        host.rootView = OverlayView(text: text, urgency: urgency, fontSize: fontSize)
        // Monospaced digits: size only changes with urgency, text length, font size or display layout.
        if shown?.urgency != urgency || shown?.text.count != text.count || shown?.screen != area
            || shown?.fontSize != fontSize || !panel.isVisible {
            let size = host.fittingSize
            let x = urgency == .final ? area.midX - size.width / 2 : area.maxX - size.width - 16
            panel.setFrame(NSRect(x: x, y: area.maxY - size.height - 16, width: size.width, height: size.height), display: true)
            panel.orderFrontRegardless()
        }
        shown = (text, urgency, area, fontSize)
    }
}

private struct OverlayView: View {
    let text: String
    let urgency: Urgency
    let fontSize: Double

    var body: some View {
        let size = urgency == .final ? fontSize * 3 : fontSize  // final countdown: 3× bigger
        Text(text)
            .font(.system(size: size, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white)
            .padding(.horizontal, size * 0.6)
            .padding(.vertical, size * 0.3)
            .background(color, in: .rect(cornerRadius: size * 0.45))
    }

    private var color: Color {
        switch urgency {
        case .normal: .black
        case .amber: .orange
        case .red, .final: .red
        }
    }
}

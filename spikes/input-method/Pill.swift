// The floating control that shows Yapp is on and stops it with one click.
import Cocoa
import SwiftUI

@MainActor @Observable
final class PillState {
    enum Phase { case preparing, listening, closing, fixing }
    var phase = Phase.preparing
    var level: Float = 0
}

struct PillView: View {
    let state: PillState
    var stop: () -> Void = {}

    var body: some View {
        HStack(spacing: 10) {
            switch state.phase {
            case .preparing, .fixing: ProgressView().controlSize(.small).frame(width: 27)
            case .listening, .closing: LevelBars(level: state.level).frame(width: 27, height: 18)
            }
            Text(label).font(.callout.weight(.medium)).fixedSize()
            if state.phase != .fixing {
                Button(action: stop) { Label("หยุด", systemImage: "stop.fill") }
                    .buttonStyle(StopStyle())
                    .help("หยุดฟัง (⌃⌥⌘Y)")
            }
        }
        .padding(.leading, 14).padding(.trailing, state.phase == .fixing ? 14 : 8)
        .frame(height: 40)
        // Opaque: the text must stay readable over any app.
        .background(Color(nsColor: .windowBackgroundColor), in: .capsule)
        .overlay { Capsule().strokeBorder(.separator) }
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        .padding(12)
    }

    private var label: String {
        switch state.phase {
        case .preparing: "กำลังเปิดไมค์…"
        case .listening: "Yapp กำลังฟัง"
        case .closing: "เงียบไป กำลังจะปิด"
        case .fixing: "กำลังแก้คำ…"
        }
    }
}

/// System button styles turn grey here, because this window is never the active one.
private struct StopStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 10).frame(height: 26)
            .background(Color(red: 0.8, green: 0.1, blue: 0.12), in: .capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.capsule)
    }
}

private struct LevelBars: View {
    let level: Float
    var body: some View {
        // -50 dB is quiet, -15 dB is loud speech.
        let loud = CGFloat(min(max((20 * log10(max(level, 0.0001)) + 50) / 35, 0), 1))
        HStack(spacing: 3) {
            ForEach([0.55, 0.85, 1, 0.75, 0.5], id: \.self) { share in
                Capsule().fill(.red).frame(width: 3, height: 4 + 14 * loud * share)
            }
        }
        .animation(.easeOut(duration: 0.12), value: loud)
        .accessibilityHidden(true)
    }
}

/// Never takes focus from the app being typed into.
@MainActor
final class Pill {
    let state = PillState()
    private var panel: NSPanel?

    private final class Host: NSHostingView<PillView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    func show(on screen: NSScreen?, stop: @escaping () -> Void) {
        hide()
        state.phase = .preparing
        state.level = 0
        let host = Host(rootView: PillView(state: state, stop: stop))
        let panel = Panel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        // Fixed width, so the pill stays centred when its text changes.
        let area = (screen ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        panel.setFrame(NSRect(x: area.midX - 160, y: area.minY + 24, width: 320, height: 64), display: true)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}

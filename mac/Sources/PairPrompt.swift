import AppKit
import SwiftUI

/// The little window that pops up when a phone asks to pair: its name, the code to compare, Pair / Not me.
final class PairPrompt {
    static let shared = PairPrompt()
    private var panel: NSPanel?

    func show(sync: PhoneSync) {
        guard let request = sync.request else { return }
        close()
        let view = PairPromptView(request: request,
                                  pair: { sync.answer(true) },
                                  decline: { sync.answer(false) })
        let hosting = NSHostingView(rootView: view)
        let size = hosting.fittingSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = hosting
        [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].forEach { panel.standardWindowButton($0)?.isHidden = true }
        if let screen = NSScreen.main {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - size.width / 2, y: screen.visibleFrame.maxY - size.height - 40))
        }
        panel.orderFrontRegardless()
        NSSound(named: "Pop")?.play()
        self.panel = panel
        // The phone gives up after three minutes, so the window does too.
        DispatchQueue.main.asyncAfter(deadline: .now() + 180) { [weak self, weak panel] in
            if let panel, self?.panel === panel { self?.close() }
        }
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct PairPromptView: View {
    let request: PairRequest
    let pair: () -> Void
    let decline: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text("📱").font(.system(size: 30))
            Text("\(request.phoneName) wants to sync with Peel")
                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
            Text("Check the phone shows the same code:")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
            Text(request.code)
                .font(.system(size: 26, weight: .heavy, design: .rounded).monospacedDigit())
                .padding(.horizontal, 14).padding(.vertical, 4)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
            HStack(spacing: 8) {
                Button(action: decline) {
                    Text("Not me").frame(width: 92, height: 26)
                }
                .buttonStyle(.plain)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
                Button(action: pair) {
                    Text("Pair ♡").foregroundStyle(.white).frame(width: 92, height: 26)
                }
                .buttonStyle(.plain)
                .background(Capsule().fill(Color(nsColor: NoteColor.heart)))
                .keyboardShortcut(.defaultAction)
            }
            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
        }
        .padding(.horizontal, 22).padding(.vertical, 18)
        .frame(width: 280)
    }
}

import SwiftUI

/// La petite barre en bas de l'écran.
@MainActor
final class Overlay {
    enum Content: Equatable {
        case listening([Float]), thinking, message(String)
    }

    final class Model: ObservableObject {
        @Published var content: Content = .thinking
    }

    private let model = Model()
    private var hideTimer: Task<Void, Never>?
    private lazy var panel: NSPanel = {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 34),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: OverlayView(model: model))
        return panel
    }()

    func show(_ content: Content) {
        hideTimer?.cancel()
        model.content = content
        guard !panel.isVisible else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.minY + 4))
        }
        panel.orderFrontRegardless()
    }

    func hide() {
        hideTimer?.cancel()
        panel.orderOut(nil)
        // Arrête l'animation, qui continuerait sinon à tourner derrière une barre invisible.
        model.content = .message("")
    }

    func flash(_ text: String) {
        show(.message(text))
        hideTimer = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { hide() }
        }
    }
}

struct OverlayView: View {
    @ObservedObject var model: Overlay.Model

    var body: some View {
        content
            .foregroundStyle(.white)
            .padding(.horizontal, 8.5)
            .frame(height: 24)
            // Le voile gris garde les traits blancs lisibles, même devant une page blanche.
            .background(Capsule().fill(Color(white: 0.25).opacity(0.6)))
            .background(Blur())
            .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var content: some View {
        switch model.content {
        case .listening(let levels):
            HStack(spacing: 2) {
                ForEach(levels.indices, id: \.self) { i in
                    Capsule(style: .circular).frame(width: 2.5, height: 4 + 10 * CGFloat(levels[i]))
                }
            }
            // Largeur en points entiers : les traits tombent pile sur les pixels et leurs bouts ronds restent nets.
            .frame(width: 39, alignment: .leading)
            .animation(.easeOut(duration: 0.1), value: levels)
        case .thinking:
            TimelineView(.animation) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().frame(width: 4, height: 4)
                            .opacity(0.35 + 0.65 * max(0, sin(time * 5 - Double(i) * 0.8)))
                    }
                }
            }
        case .message(let text):
            Text(text).font(.system(size: 11, weight: .medium)).lineLimit(1)
        }
    }

    /// Floute ce qui se trouve derrière la barre, dans les autres apps.
    private struct Blur: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView {
            let view = NSVisualEffectView()
            view.material = .hudWindow
            view.blendingMode = .behindWindow
            view.state = .active
            view.appearance = NSAppearance(named: .darkAqua)
            view.wantsLayer = true
            view.layer?.cornerRadius = 12
            view.layer?.masksToBounds = true
            return view
        }

        func updateNSView(_ view: NSVisualEffectView, context: Context) {}
    }
}

/// Le W du logo.
struct LogoShape: Shape {
    static let ratio: CGFloat = 394.2 / 392
    private static let points: [(CGFloat, CGFloat)] = [
        (314.9, 316), (413.4, 316), (413.4, 584.8), (462.7, 584.8), (462.7, 316), (561.3, 316),
        (561.3, 584.8), (610.6, 584.8), (610.6, 316), (709.1, 316), (709.1, 613.9), (635.2, 613.9),
        (635.2, 708), (536.6, 708), (536.6, 613.9), (487.4, 613.9), (487.4, 708), (388.8, 708),
        (388.8, 613.9), (314.9, 613.9),
    ]

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines(Self.points.map { x, y in
                CGPoint(x: rect.minX + (x - 314.9) / 394.2 * rect.width,
                        y: rect.minY + (y - 316) / 392 * rect.height)
            })
            path.closeSubpath()
        }
    }
}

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
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 60),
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
            panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.minY + 12))
        }
        panel.orderFrontRegardless()
    }

    func hide() {
        hideTimer?.cancel()
        panel.orderOut(nil)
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
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(Capsule().fill(.black))
            .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var content: some View {
        switch model.content {
        case .listening(let levels):
            HStack(spacing: 3) {
                ForEach(levels.indices, id: \.self) { i in
                    Capsule().fill(.white).frame(width: 3, height: 4 + 20 * CGFloat(levels[i]))
                }
            }
            .animation(.easeOut(duration: 0.1), value: levels)
        case .thinking:
            TimelineView(.animation) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().fill(.white).frame(width: 5, height: 5)
                            .opacity(0.35 + 0.65 * max(0, sin(time * 5 - Double(i) * 0.8)))
                    }
                }
            }
        case .message(let text):
            Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(.white).lineLimit(1)
        }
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

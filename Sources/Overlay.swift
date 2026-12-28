import SwiftUI

/// La petite barre en bas de l'écran.
@MainActor
final class Overlay {
    enum Content: Equatable {
        case listening([Float]), thinking, message(String)
    }

    final class Model: ObservableObject {
        @Published var content: Content = .thinking
        var startedAt = Date()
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
        if case .listening = content {
            // Une nouvelle dictée commence : la durée repart de zéro.
            if case .listening = model.content, panel.isVisible {} else { model.startedAt = Date() }
        }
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
    private let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)

    var body: some View {
        content
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(shape.fill(.black))
            .overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var content: some View {
        switch model.content {
        case .listening(let levels):
            HStack(spacing: 6) {
                HStack(spacing: 1.5) {
                    ForEach(levels.indices, id: \.self) { i in
                        Capsule().frame(width: 1.5, height: 3 + 7 * CGFloat(levels[i]))
                    }
                }
                .animation(.easeOut(duration: 0.1), value: levels)
                TimelineView(.periodic(from: model.startedAt, by: 1)) { timeline in
                    let seconds = max(0, Int(timeline.date.timeIntervalSince(model.startedAt)))
                    Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                        .font(.system(size: 9, weight: .medium).monospacedDigit())
                        .fixedSize()
                }
            }
        case .thinking:
            TimelineView(.animation) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                HStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().frame(width: 3, height: 3)
                            .opacity(0.35 + 0.65 * max(0, sin(time * 5 - Double(i) * 0.8)))
                    }
                }
            }
        case .message(let text):
            Text(text).font(.system(size: 10, weight: .medium)).lineLimit(1)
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

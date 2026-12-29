import SwiftUI

/// Le petit rond en bas de l'écran.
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
            panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.minY))
        }
        panel.orderFrontRegardless()
    }

    func hide() {
        hideTimer?.cancel()
        panel.orderOut(nil)
        // Arrête l'animation, qui continuerait sinon à tourner derrière un rond invisible.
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

    private static let size: CGFloat = 44
    /// Le rond beige à l'intérieur : petit au silence, il grandit avec la voix. Le tour blanc reste fixe.
    private static let quietDisc: CGFloat = 22, loudDisc: CGFloat = 36
    private static let beige = Color(red: 0.94, green: 0.925, blue: 0.895)
    private static let ink = Color(red: 0.18, green: 0.2, blue: 0.22)
    /// Le trait du milieu bouge le plus, ceux des bords à peine.
    private static let weights: [CGFloat] = [0.1, 0.38, 1, 0.38, 0.1]

    var body: some View {
        content
            .foregroundStyle(Self.ink)
            .frame(minWidth: Self.size, minHeight: Self.size)
            .background(Capsule().fill(.white).shadow(color: .black.opacity(0.16), radius: 2.5, y: 1))
            .overlay(Capsule().strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var content: some View {
        switch model.content {
        case .listening(let levels):
            bars(Self.heights(levels))
                .background(disc(Self.quietDisc + (Self.loudDisc - Self.quietDisc) * CGFloat(levels.max() ?? 0)))
                .animation(.easeOut(duration: 0.12), value: levels)
        case .thinking:
            TimelineView(.animation) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                HStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { i in
                        // Les points sautent l'un après l'autre, puis se reposent un instant.
                        let jump = max(0, sin(time * 6 - Double(i) * 0.8))
                        Circle().frame(width: 4, height: 4).offset(y: 1.5 - 5 * CGFloat(jump))
                    }
                }
                .background(disc(30))
            }
        case .message(let text):
            Text(text).font(.system(size: 12, weight: .medium)).lineLimit(1).padding(.horizontal, 16)
        }
    }

    private func disc(_ size: CGFloat) -> some View {
        Circle().fill(Self.beige).frame(width: size, height: size)
    }

    private func bars(_ heights: [CGFloat]) -> some View {
        HStack(spacing: 2) {
            ForEach(heights.indices, id: \.self) { i in
                RoundedRectangle(cornerRadius: 0.8).frame(width: 2, height: heights[i])
            }
        }
    }

    /// Cinq traits de 3 points au silence, jusqu'à 18 au milieu quand la voix monte.
    private static func heights(_ levels: [Float]) -> [CGFloat] {
        guard levels.count >= weights.count else { return Array(repeating: 3, count: weights.count) }
        let voice = CGFloat(levels.max() ?? 0)
        return weights.indices.map { i in
            // Chaque trait suit aussi sa propre bande, pour que les deux côtés ne bougent pas à l'identique.
            let band = CGFloat(levels[i * (levels.count - 1) / (weights.count - 1)])
            return 3 + 15 * weights[i] * (0.7 * voice + 0.3 * band)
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

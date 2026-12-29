import SwiftUI

/// Le petit rond en bas de l'écran.
@MainActor
final class Overlay {
    enum Content: Equatable {
        case listening([Float]), thinking, done, message(String)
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

    /// Le texte est collé : une coche, puis le rond disparaît.
    func finish() { show(.done, for: .seconds(0.9)) }

    func flash(_ text: String) { show(.message(text), for: .seconds(2)) }

    private func show(_ content: Content, for duration: Duration) {
        show(content)
        hideTimer = Task {
            try? await Task.sleep(for: duration)
            if !Task.isCancelled { hide() }
        }
    }
}

struct OverlayView: View {
    @ObservedObject var model: Overlay.Model

    private static let size: CGFloat = 44
    private static let beige = Color(red: 0.94, green: 0.925, blue: 0.895)
    private static let ink = Color(red: 0.18, green: 0.2, blue: 0.22)
    /// Au silence, chaque trait est un point rond : sa hauteur égale sa largeur.
    private static let stroke: CGFloat = 3
    /// Le trait du milieu bouge le plus, ceux des bords à peine.
    private static let weights: [CGFloat] = [0.12, 0.45, 1, 0.45, 0.12]

    var body: some View {
        content
            .foregroundStyle(Self.ink)
            .frame(minWidth: Self.size, minHeight: Self.size)
            // Le rond blanc et le rond beige ne bougent jamais : seuls les traits suivent la voix.
            .background(Circle().fill(Self.beige).frame(width: 30, height: 30).opacity(showsBars ? 1 : 0))
            .background(Capsule().fill(.white).shadow(color: .black.opacity(0.16), radius: 2.5, y: 1))
            .overlay(Capsule().strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
            .animation(.easeOut(duration: 0.15), value: showsBars)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var showsBars: Bool {
        switch model.content {
        case .listening, .thinking: true
        case .done, .message: false
        }
    }

    @ViewBuilder private var content: some View {
        switch model.content {
        case .listening(let levels):
            bars(Self.heights(levels)).animation(.easeOut(duration: 0.1), value: levels)
        case .thinking:
            bars(Self.heights([]))
        case .done:
            Check()
        case .message(let text):
            Text(text).font(.system(size: 12, weight: .medium)).lineLimit(1).padding(.horizontal, 16)
        }
    }

    private func bars(_ heights: [CGFloat]) -> some View {
        HStack(spacing: 2) {
            ForEach(heights.indices, id: \.self) { i in
                Capsule(style: .circular).frame(width: Self.stroke, height: heights[i])
            }
        }
    }

    /// Cinq points au silence, jusqu'à 19 points de haut au milieu quand la voix monte.
    private static func heights(_ levels: [Float]) -> [CGFloat] {
        guard levels.count >= weights.count else { return Array(repeating: stroke, count: weights.count) }
        let voice = CGFloat(levels.max() ?? 0)
        return weights.indices.map { i in
            // Chaque trait suit aussi sa propre bande, pour que les deux côtés ne bougent pas à l'identique.
            let band = CGFloat(levels[i * (levels.count - 1) / (weights.count - 1)])
            return stroke + 16 * weights[i] * (0.7 * voice + 0.3 * band)
        }
    }

    /// La coche se trace d'un geste.
    private struct Check: View {
        @State private var progress: CGFloat = 0

        var body: some View {
            Path { path in
                path.addLines([CGPoint(x: 1.5, y: 7.5), CGPoint(x: 6, y: 12), CGPoint(x: 15.5, y: 2)])
            }
            .trim(from: 0, to: progress)
            .stroke(style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            .frame(width: 17, height: 14)
            .onAppear { withAnimation(.easeOut(duration: 0.25).delay(0.05)) { progress = 1 } }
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

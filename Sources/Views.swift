import SwiftUI

// MARK: Style, repris du site : Inter, blanc cassé, orange, boutons en relief

private enum Theme {
    static let background = dynamic(0xF6F6F6, 0x1B1B1B)
    static let card = dynamic(0xFFFFFF, 0x262626)
    static let ink = dynamic(0x191919, 0xF4F4F4)
    static let soft = dynamic(0x5C5C5C, 0xA8A8A8)
    static let line = dynamic(0xE1E1E1, 0x383838)
    static let keyEdge = dynamic(0xBDBDBD, 0x0E0E0E)
    static let orange = dynamic(0xFF5C00, 0xFF5C00)
    static let orangeEdge = dynamic(0xC94700, 0xA33A00)
    static let tag = dynamic(0xFFDCCB, 0x4A2410)
    static let tagInk = dynamic(0xB03E00, 0xFFB38C)

    private static func dynamic(_ light: Int, _ dark: Int) -> Color {
        func color(_ hex: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        let (day, night) = (color(light), color(dark))
        return Color(nsColor: NSColor(name: nil) {
            $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? night : day
        })
    }
}

private enum InterWeight: String { case regular = "Regular", medium = "Medium", semibold = "SemiBold" }

private extension Font {
    static func inter(_ size: CGFloat, _ weight: InterWeight = .regular) -> Font {
        .custom("Inter-\(weight.rawValue)", fixedSize: size)
    }
}

/// Bouton en relief : la face s'enfonce au clic.
private struct ReliefButton: ButtonStyle {
    var primary = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        configuration.label
            .font(.inter(13, .medium))
            .foregroundStyle(primary ? .white : Theme.ink)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(shape.fill(primary ? Theme.orange : Theme.card))
            .overlay(shape.strokeBorder(Theme.line, lineWidth: primary ? 0 : 1))
            .offset(y: configuration.isPressed ? 3 : 0)
            .background(shape.fill(primary ? Theme.orangeEdge : Theme.keyEdge).offset(y: 3))
            .padding(.bottom, 3)
            .compositingGroup()
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Rectangle())
    }
}

private struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line))
    }
}

private struct TrashButton: View {
    let label: String
    let action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            Image(systemName: "trash").font(.system(size: 12)).frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(hovered ? Theme.orange : Theme.soft)
        .onHover { hovered = $0 }
        .help("Supprimer")
        .accessibilityLabel(label)
    }
}

// MARK: Fenêtre

enum Page: String, CaseIterable, Identifiable {
    case history = "Historique", shortcut = "Raccourci", words = "Mots", model = "Modèle"
    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .history: "Clique sur un texte pour le copier."
        case .shortcut: "Une touche, ou plusieurs pressées ensemble."
        case .words: "Ajoute les mots que Whispr écrit mal. Il les corrigera tout seul."
        case .model: "Tout tourne sur ton Mac. Ta voix ne part pas sur Internet."
        }
    }
}

@MainActor
final class Navigation: ObservableObject {
    static let shared = Navigation()
    @Published var page = Page.history
}

struct MainView: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var navigation = Navigation.shared
    private var page: Page { navigation.page }

    var body: some View {
        VStack(spacing: 0) {
            menu
            Theme.line.frame(height: 1)
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(page.rawValue).font(.inter(32, .medium)).tracking(-1.2)
                    Text(page.subtitle).font(.inter(14)).foregroundStyle(Theme.soft)
                }
                .padding(.bottom, 4)
                if !store.micAllowed || !store.keyboardAllowed { PermissionsCard(store: store) }
                // Les quatre pages restent prêtes : en changer ne fait que montrer l'une et cacher les autres.
                ZStack(alignment: .topLeading) {
                    visible(.history) { HistoryPage(store: store) }
                    visible(.shortcut) { ShortcutPage(store: store, isVisible: page == .shortcut) }
                    visible(.words) { WordsPage(store: store, isVisible: page == .words) }
                    visible(.model) { ModelPage(store: store) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(.top, 34)
            .padding(.horizontal, 28)
            .frame(maxWidth: 680, maxHeight: .infinity, alignment: .topLeading)
        }
        .font(.inter(14))
        .foregroundStyle(Theme.ink)
        .frame(minWidth: 620, maxWidth: .infinity, minHeight: 500, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .tint(Theme.orange)
    }

    private func visible(_ item: Page, @ViewBuilder _ content: () -> some View) -> some View {
        content()
            .opacity(page == item ? 1 : 0)
            .allowsHitTesting(page == item)
            .accessibilityHidden(page != item)
    }

    private var menu: some View {
        HStack(spacing: 24) {
            LogoShape().fill(Theme.ink).frame(width: 20, height: 20).accessibilityHidden(true)
            ForEach(Page.allCases) { item in
                Button { navigation.page = item } label: {
                    Text(item.rawValue)
                        .font(.inter(14, .medium))
                        .foregroundStyle(page == item ? Theme.ink : Theme.soft)
                        .frame(height: 44)
                        .overlay(alignment: .bottom) {
                            Theme.orange.frame(height: 2).opacity(page == item ? 1 : 0)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(page == item ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
    }
}

private struct PermissionsCard: View {
    @ObservedObject var store: Store
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Pour dicter, Whispr a besoin de ton accord").font(.inter(14, .medium))
                if !store.micAllowed { row("Micro : pour t'entendre", Permissions.askMicrophone) }
                if !store.keyboardAllowed {
                    row("Accessibilité : pour la touche et le collage", Permissions.askKeyboard)
                }
            }
        }
    }

    private func row(_ text: String, _ action: @escaping () -> Void) -> some View {
        HStack {
            Text(text).foregroundStyle(Theme.soft)
            Spacer()
            Button("Autoriser", action: action).buttonStyle(ReliefButton())
        }
    }
}

// MARK: Historique

private struct HistoryPage: View {
    @ObservedObject var store: Store
    @State private var copied: UUID?

    var body: some View {
        if store.history.isEmpty {
            Card(padding: 24) {
                Text("Maintiens \(Text(store.shortcut.label).font(.inter(14, .semibold))), parle, puis relâche. Tes textes arriveront ici.")
                    .foregroundStyle(Theme.soft)
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(store.history) { item in
                        HistoryRow(item: item, copied: copied == item.id, copy: { copy(item) }, delete: { store.delete(item) })
                    }
                }
                .padding(.bottom, 28)
            }
            .scrollIndicators(.never)
        }
    }

    private func copy(_ item: Transcript) {
        Paster.copy(item.text)
        copied = item.id
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if copied == item.id { copied = nil }
        }
    }
}

private struct HistoryRow: View {
    let item: Transcript
    let copied: Bool
    let copy: () -> Void
    let delete: () -> Void

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "d MMMM, HH:mm"
        return formatter
    }()

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                Button(action: copy) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(item.text).lineSpacing(3).multilineTextAlignment(.leading)
                        Text(copied ? "Copié" : Self.formatter.string(from: item.date))
                            .font(.inter(12, copied ? .medium : .regular))
                            .foregroundStyle(copied ? Theme.tagInk : Theme.soft)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Copier")
                TrashButton(label: "Supprimer cette dictée", action: delete)
            }
        }
    }
}

// MARK: Raccourci

private struct KeyCap: View {
    let name: String
    var body: some View {
        // « ⌘ droite » : le symbole en grand, le côté en petit.
        let parts = name.split(separator: " ", maxSplits: 1).map(String.init)
        let shape = RoundedRectangle(cornerRadius: 14)
        VStack(spacing: 3) {
            Text(parts.first ?? name).font(.inter(name.count > 8 && parts.count == 1 ? 14 : 22, .medium))
            if parts.count > 1 { Text(parts[1]).font(.inter(10)).foregroundStyle(Theme.soft) }
        }
        .padding(.horizontal, 12)
        .frame(minWidth: 64, minHeight: 64)
        .background(shape.fill(Theme.card))
        .overlay(shape.strokeBorder(Theme.line))
        .background(shape.fill(Theme.keyEdge).offset(y: 5))
        .padding(.bottom, 5)
    }
}

private struct ShortcutPage: View {
    @ObservedObject var store: Store
    let isVisible: Bool
    @State private var monitor: Any?
    @State private var pressed: [Shortcut.Key] = []
    @State private var hint = ""

    private var isListening: Bool { monitor != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card(padding: 20) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        if isListening, pressed.isEmpty {
                            Text("Presse tes touches, puis relâche").foregroundStyle(Theme.soft).frame(height: 69)
                        } else {
                            ForEach(isListening ? pressed : store.shortcut.keys, id: \.code) { KeyCap(name: $0.name) }
                        }
                        Spacer(minLength: 0)
                        Button(isListening ? "Annuler" : "Changer") { isListening ? stop() : listen() }
                            .buttonStyle(ReliefButton(primary: !isListening))
                    }
                    if !hint.isEmpty {
                        Text(hint).foregroundStyle(Theme.tagInk).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Card(padding: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    line("Maintiens", "pour dicter une phrase, puis relâche.")
                    line("Appuie deux fois", "pour parler sans rien tenir. Un appui de plus termine.")
                    line("Échap", "annule la dictée.")
                }
            }
            Card {
                Toggle(isOn: Binding(get: { store.opensAtLogin }, set: { store.setOpensAtLogin($0) })) {
                    Text("Ouvrir Whispr au démarrage du Mac").frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
            }
        }
        .onChange(of: isVisible) { stop() }
        .onDisappear(perform: stop)
    }

    private func line(_ strong: String, _ rest: String) -> some View {
        Text("\(Text(strong).font(.inter(14, .semibold)).foregroundColor(Theme.ink)) \(rest)").foregroundStyle(Theme.soft)
    }

    private func listen() {
        hint = ""
        pressed = []
        Dictation.shared.hotkey.paused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { event in
            capture(event)
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        Dictation.shared.hotkey.paused = false
    }

    /// Ajoute chaque touche pressée ; le premier relâchement valide l'ensemble.
    private func capture(_ event: NSEvent) {
        let code = Int64(event.keyCode)
        if event.type == .flagsChanged {
            guard let key = Shortcut.modifierKeys[code] else { return }
            UInt64(event.modifierFlags.rawValue) & key.bit != 0 ? add(code, key.name) : validate()
        } else if event.type == .keyUp {
            validate()
        } else if code == 53 {
            stop()
        } else if !event.isARepeat {
            let character = event.characters(byApplyingModifiers: [])?.uppercased() ?? ""
            add(code, Shortcut.functionKeys[code] ?? (code == 49 ? "Espace" : character.isEmpty ? "Touche \(code)" : character))
        }
    }

    private func add(_ code: Int64, _ name: String) {
        if !pressed.contains(where: { $0.code == code }) { pressed.append(.init(code: code, name: name)) }
    }

    private func validate() {
        guard !pressed.isEmpty else { return }
        let shortcut = Shortcut(keys: pressed)
        pressed = []
        if shortcut.isAllowed {
            store.shortcut = shortcut
            stop()
        } else {
            hint = "\(shortcut.label) sert déjà à écrire ou à d'autres raccourcis. Ajoute fn, ⌥ ou ⌃ avec."
        }
    }
}

// MARK: Mots

/// Range les mots à la suite et passe à la ligne quand il n'y a plus de place.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = arrange(subviews, width)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, arrange(subviews, bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, _ width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        return subviews.map { view in
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            defer { x += size.width + spacing; rowHeight = max(rowHeight, size.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

private struct WordsPage: View {
    @ObservedObject var store: Store
    let isVisible: Bool
    @State private var word = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 10) {
                TextField("Nouveau mot", text: $word)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .frame(height: 35)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
                    .onSubmit(add)
                    .disabled(!isVisible)
                Button("Ajouter", action: add).buttonStyle(ReliefButton()).disabled(cleaned.isEmpty)
            }
            ScrollView {
                FlowLayout {
                    ForEach(store.words, id: \.self) { item in
                        HStack(spacing: 6) {
                            Text(item).font(.inter(13, .medium)).lineLimit(1)
                            Button { store.words.removeAll { $0 == item } } label: {
                                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                    .frame(width: 18, height: 18).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Supprimer")
                            .accessibilityLabel("Supprimer \(item)")
                        }
                        .foregroundStyle(Theme.tagInk)
                        .padding(.leading, 11)
                        .padding(.trailing, 5)
                        .frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.tag))
                    }
                }
                .padding(.bottom, 28)
            }
            .scrollIndicators(.never)
        }
    }

    private var cleaned: String { word.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func add() {
        guard !cleaned.isEmpty else { return }
        if !store.words.contains(cleaned) { store.words.insert(cleaned, at: 0) }
        word = ""
    }
}

// MARK: Modèle

private struct ModelPage: View {
    @ObservedObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(ModelChoice.allCases) { choice in
                    let selected = store.model == choice
                    Button { store.model = choice } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Text(choice.memory).font(.inter(26, .medium)).tracking(-0.9)
                                Text("de mémoire").font(.inter(12)).foregroundStyle(Theme.soft)
                                Spacer(minLength: 0)
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 18))
                                    .foregroundStyle(selected ? Theme.orange : Theme.line)
                            }
                            Text(choice.name).font(.inter(15, .medium)).padding(.top, 10)
                            Text(choice.detail).font(.inter(13)).foregroundStyle(Theme.soft)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if selected { status }
                        }
                        .multilineTextAlignment(.leading)
                        .padding(18)
                        .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(selected ? Theme.orange : Theme.line, lineWidth: selected ? 2 : 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if case .failed(let message) = store.modelState {
                HStack {
                    Text("Échec : \(message)").foregroundStyle(Theme.tagInk).lineLimit(3)
                    Spacer()
                    Button("Réessayer") { store.prepareModel() }.buttonStyle(ReliefButton())
                }
            }
            Text("Ton Mac a \(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) Go de mémoire. Whispr libère la sienne après 10 minutes sans dictée.")
                .font(.inter(13))
                .foregroundStyle(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var status: some View {
        switch store.modelState {
        case .downloading(let fraction):
            ProgressView(value: min(1, max(0, fraction))) {
                Text("Téléchargement : \(Int(fraction * 100)) %").font(.inter(12))
            }
        case .loading: tag("Chargement…")
        case .ready: tag("Prêt")
        case .failed: tag("Indisponible")
        }
    }

    private func tag(_ text: String) -> some View {
        Text(text).font(.inter(12, .medium)).foregroundStyle(Theme.tagInk)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(Theme.tag))
    }
}

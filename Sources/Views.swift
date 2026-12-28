import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case history = "Historique", shortcut = "Raccourci", words = "Mots", model = "Modèle"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .history: "clock"
        case .shortcut: "keyboard"
        case .words: "character.book.closed"
        case .model: "cpu"
        }
    }
}

struct MainView: View {
    @ObservedObject var store = Store.shared
    @State var page: Page = .history

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 20) {
                Text(page.rawValue).font(.system(size: 24, weight: .semibold))
                if !store.micAllowed || !store.keyboardAllowed { PermissionsCard(store: store) }
                switch page {
                case .history: HistoryPage(store: store)
                case .shortcut: ShortcutPage(store: store)
                case .words: WordsPage(store: store)
                case .model: ModelPage(store: store)
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 680, minHeight: 460)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(.primary)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                LogoShape().fill(.primary).frame(width: 20, height: 20)
                Text("Whispr").font(.system(size: 16, weight: .semibold))
            }
            .padding(.leading, 10)
            .padding(.bottom, 18)
            ForEach(Page.allCases) { item in
                Button { page = item } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.icon).frame(width: 18)
                        Text(item.rawValue)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 7).fill(.primary.opacity(page == item ? 0.1 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 28)
        .frame(width: 180)
        .background(.primary.opacity(0.03))
    }
}

private struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(.primary.opacity(0.05)))
    }
}

private struct PermissionsCard: View {
    @ObservedObject var store: Store
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("Pour dicter, Whispr a besoin de ton accord").fontWeight(.medium)
                if !store.micAllowed { row("Micro : pour t'entendre", Permissions.askMicrophone) }
                if !store.keyboardAllowed {
                    row("Accessibilité : pour la touche et le collage", Permissions.askKeyboard)
                }
            }
        }
    }

    private func row(_ text: String, _ action: @escaping () -> Void) -> some View {
        HStack {
            Text(text).foregroundStyle(.secondary)
            Spacer()
            Button("Autoriser", action: action)
        }
    }
}

private struct HistoryPage: View {
    @ObservedObject var store: Store
    @State private var copied: UUID?

    var body: some View {
        if store.history.isEmpty {
            Text("Maintiens **\(store.shortcut.label)**, parle, puis relâche. Tes textes arriveront ici.")
                .foregroundStyle(.secondary)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(store.history) { item in
                        HStack(alignment: .top, spacing: 12) {
                            Button { copy(item) } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.text).multilineTextAlignment(.leading)
                                    Text(copied == item.id ? "Copié" : Self.format(item.date))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Cliquer pour copier")
                            Button { store.delete(item) } label: { Image(systemName: "trash") }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                                .help("Supprimer")
                                .accessibilityLabel("Supprimer")
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 10).fill(.primary.opacity(0.05)))
                    }
                }
            }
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

    private static func format(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.wide).hour().minute().locale(Locale(identifier: "fr_FR")))
    }
}

private struct ShortcutPage: View {
    @ObservedObject var store: Store
    @State private var monitor: Any?
    @State private var pressed: [Shortcut.Key] = []
    @State private var hint = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Raccourci de dictée")
                        Spacer()
                        Button(buttonTitle) { monitor == nil ? listen() : stop() }
                            .controlSize(.large)
                    }
                    Text("Clique, puis presse une touche, ou plusieurs ensemble.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if !hint.isEmpty {
                Text(hint).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("**Maintiens** le raccourci pour dicter une phrase, puis relâche.")
                Text("**Appuie deux fois** pour parler sans rien tenir. Appuie encore une fois pour finir.")
                Text("**Échap** annule la dictée.")
            }
            .foregroundStyle(.secondary)
            Card {
                Toggle(isOn: Binding(get: { store.opensAtLogin }, set: { store.opensAtLogin = $0 })) {
                    Text("Ouvrir Whispr au démarrage du Mac").frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
            }
        }
        .onDisappear(perform: stop)
    }

    private var buttonTitle: String {
        if monitor == nil { return store.shortcut.label }
        return pressed.isEmpty ? "Presse tes touches…" : Shortcut(keys: pressed).label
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

private struct WordsPage: View {
    @ObservedObject var store: Store
    @State private var word = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Ajoute les mots que Whispr écrit mal. Il les corrigera tout seul.")
                .foregroundStyle(.secondary)
            HStack {
                TextField("Nouveau mot", text: $word).textFieldStyle(.roundedBorder).onSubmit(add)
                Button("Ajouter", action: add).disabled(cleaned.isEmpty)
            }
            .controlSize(.large)
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(store.words, id: \.self) { item in
                        HStack {
                            Text(item)
                            Spacer()
                            Button { store.words.removeAll { $0 == item } } label: { Image(systemName: "trash") }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Supprimer \(item)")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(0.05)))
                    }
                }
            }
        }
    }

    private var cleaned: String { word.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func add() {
        guard !cleaned.isEmpty else { return }
        if !store.words.contains(cleaned) { store.words.insert(cleaned, at: 0) }
        word = ""
    }
}

private struct ModelPage: View {
    @ObservedObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(ModelChoice.allCases) { choice in
                Button { store.model = choice } label: {
                    HStack(spacing: 12) {
                        Image(systemName: store.model == choice ? "largecircle.fill.circle" : "circle")
                        VStack(alignment: .leading, spacing: 4) {
                            Text(choice.name).fontWeight(.medium)
                            Text(choice.detail).foregroundStyle(.secondary)
                            if store.model == choice { status }
                        }
                        Spacer()
                        Text(choice.memory).foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 10).fill(.primary.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(.primary.opacity(store.model == choice ? 0.6 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Text("Ton Mac a \(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) Go de mémoire. Tout tourne dessus : ta voix ne part pas sur Internet. Après 10 minutes sans dictée, Whispr libère la mémoire.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
    }

    @ViewBuilder private var status: some View {
        switch store.modelState {
        case .downloading(let fraction):
            ProgressView(value: min(1, max(0, fraction))) {
                Text("Téléchargement : \(Int(fraction * 100)) %").font(.caption)
            }
        case .loading:
            Text("Chargement…").font(.caption).foregroundStyle(.secondary)
        case .ready:
            Text("Prêt").font(.caption).foregroundStyle(.secondary)
        case .failed(let message):
            HStack {
                Text("Échec : \(message)").font(.caption).lineLimit(3)
                Button("Réessayer") { store.prepareModel() }
            }
        }
    }
}

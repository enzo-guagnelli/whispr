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

private struct Label: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.inter(13, .medium)).foregroundStyle(Theme.soft) }
}

/// Bouton en relief : la face s'enfonce au clic.
private struct ReliefButton: ButtonStyle {
    var primary = true
    var compact = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        configuration.label
            .font(.inter(13, .medium))
            .foregroundStyle(primary ? .white : Theme.ink)
            .padding(.horizontal, compact ? 10 : 14)
            .frame(height: compact ? 24 : 32)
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

private struct Tag: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.inter(12, .medium)).monospacedDigit().foregroundStyle(Theme.tagInk)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(Theme.tag))
    }
}

private struct IconButton: View {
    let icon: String
    let label: String
    let action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12)).frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(hovered ? Theme.orange : Theme.soft)
        .onHover { hovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: Fenêtre

enum Page: String, CaseIterable, Identifiable {
    case history = "History", meetings = "Meetings", stats = "Stats", settings = "Settings"
    var id: String { rawValue }
}

@MainActor
final class Navigation: ObservableObject {
    static let shared = Navigation()
    @Published var page = Page.history
    /// La réunion ouverte dans l'onglet Meetings.
    @Published var meeting: UUID?
}

struct MainView: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var navigation = Navigation.shared
    @ObservedObject var meetings = Meetings.shared
    private var page: Page { navigation.page }

    var body: some View {
        VStack(spacing: 0) {
            menu
            Theme.line.frame(height: 1)
            VStack(alignment: .leading, spacing: 18) {
                if !store.micAllowed || !store.keyboardAllowed { PermissionsCard(store: store) }
                // Les pages restent prêtes : en changer ne fait que montrer l'une et cacher les autres.
                ZStack(alignment: .topLeading) {
                    visible(.history) { HistoryPage(store: store) }
                    visible(.meetings) { MeetingsPage(meetings: meetings, navigation: navigation, isVisible: page == .meetings) }
                    visible(.stats) { StatsPage(meetings: meetings) }
                    visible(.settings) { SettingsPage(store: store, isVisible: page == .settings) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(.top, 24)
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
            ForEach([Page.history, .meetings, .stats]) { item in
                tab(item) {
                    HStack(spacing: 6) {
                        Text(item.rawValue).font(.inter(14, .medium))
                        if item == .meetings, meetings.recordingID != nil {
                            Circle().fill(Theme.orange).frame(width: 7, height: 7).accessibilityLabel("Recording")
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            UpdateButton(meetings: meetings)
            tab(.settings) { Image(systemName: "gearshape").font(.system(size: 15, weight: .medium)) }
                .help("Settings")
                .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 28)
    }

    private func tab(_ item: Page, @ViewBuilder _ label: () -> some View) -> some View {
        Button {
            if item == .meetings, page == .meetings { navigation.meeting = nil }
            navigation.page = item
        } label: {
            label()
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
}

/// N'apparaît que si une nouvelle version existe.
private struct UpdateButton: View {
    @ObservedObject var updater = Updater.shared
    @ObservedObject var meetings: Meetings
    var body: some View {
        switch updater.state {
        case .none: EmptyView()
        case .installing: Tag("Updating…")
        case .available, .failed:
            Button(updater.state == .failed ? "Retry update" : "Update") { updater.install() }
                .buttonStyle(ReliefButton(compact: true))
                .disabled(meetings.recordingID != nil)
        }
    }
}

private struct PermissionsCard: View {
    @ObservedObject var store: Store
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                if !store.micAllowed { row("Microphone", Permissions.askMicrophone) }
                if !store.keyboardAllowed { row("Accessibility", Permissions.askKeyboard) }
            }
        }
    }

    private func row(_ text: String, _ action: @escaping () -> Void) -> some View {
        HStack {
            Text(text)
            Spacer()
            Button("Allow", action: action).buttonStyle(ReliefButton())
        }
    }
}

/// Dates et durées, écrites partout de la même façon.
private enum Format {
    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = format
        return formatter
    }
    private static let hour = formatter("HH:mm"), short = formatter("d MMMM"), long = formatter("d MMMM yyyy")
    private static let weekdayFormat = formatter("EEEEE"), fullFormat = formatter("EEEE d MMMM")

    static func time(_ date: Date) -> String { hour.string(from: date) }
    static func weekday(_ date: Date) -> String { weekdayFormat.string(from: date) }
    static func full(_ date: Date) -> String { fullFormat.string(from: date) }

    static func day(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return (calendar.isDate(date, equalTo: Date(), toGranularity: .year) ? short : long).string(from: date)
    }

    /// « 45 s », « 32 min », « 1 h 05 ».
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if seconds < 60 { return "\(Int(seconds)) s" }
        return minutes < 60 ? "\(minutes) min" : String(format: "%d h %02d", minutes / 60, minutes % 60)
    }

    /// « 04:12 », « 1:04:12 ».
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return total < 3600 ? String(format: "%02d:%02d", total / 60, total % 60)
            : String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
    }
}

/// Regroupe par jour une liste déjà triée.
private func byDay<Item>(_ items: [Item], _ date: (Item) -> Date) -> [(day: String, items: [Item])] {
    var groups: [(day: String, items: [Item])] = []
    for item in items {
        let day = Format.day(date(item))
        if groups.last?.day == day { groups[groups.count - 1].items.append(item) } else { groups.append((day, [item])) }
    }
    return groups
}

private struct CopyButton: View {
    let text: () -> String
    @State private var copied = false
    var body: some View {
        IconButton(icon: copied ? "checkmark" : "doc.on.doc", label: "Copy") {
            Paster.copy(text())
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        }
    }
}

// MARK: Historique

private struct HistoryPage: View {
    @ObservedObject var store: Store

    var body: some View {
        if store.history.isEmpty {
            Text("Hold \(Text(store.shortcut.label).font(.inter(14, .semibold)).foregroundColor(Theme.ink)) and speak")
                .foregroundStyle(Theme.soft)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(byDay(store.history, \.date), id: \.day) { group in
                        Label(group.day).padding(.top, 8)
                        ForEach(group.items) { item in
                            Card {
                                HStack(alignment: .top, spacing: 4) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(item.text).lineSpacing(3).textSelection(.enabled)
                                        Text(Format.time(item.date)).font(.inter(12)).foregroundStyle(Theme.soft)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    CopyButton { item.text }
                                    IconButton(icon: "trash", label: "Delete") { store.delete(item) }
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 28)
            }
            .scrollIndicators(.never)
        }
    }
}

// MARK: Réunions

private struct MeetingsPage: View {
    @ObservedObject var meetings: Meetings
    @ObservedObject var navigation: Navigation
    let isVisible: Bool

    var body: some View {
        if let meeting = meetings.all.first(where: { $0.id == navigation.meeting }) {
            MeetingDetail(meeting: meeting, meetings: meetings, isVisible: isVisible) { navigation.meeting = nil }
                .id(meeting.id)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                RecordCard(meetings: meetings)
                if let error = meetings.error { Text(error).foregroundStyle(Theme.tagInk) }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(byDay(meetings.all.filter { $0.id != meetings.recordingID }, \.date), id: \.day) { group in
                            Label(group.day).padding(.top, 8)
                            ForEach(group.items) { meeting in
                                Button { navigation.meeting = meeting.id } label: { row(meeting) }.buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.never)
            }
        }
    }

    private func row(_ meeting: Meeting) -> some View {
        Card {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(meeting.title.isEmpty ? "Meeting" : meeting.title).font(.inter(15, .medium)).lineLimit(1)
                    Text("\(Format.time(meeting.date)) · \(Format.duration(meeting.duration))")
                        .font(.inter(12)).foregroundStyle(Theme.soft)
                }
                Spacer(minLength: 0)
                if let work = meetings.work[meeting.id] { WorkTag(work: work) }
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.soft)
            }
            .contentShape(Rectangle())
        }
    }
}

private struct RecordCard: View {
    @ObservedObject var meetings: Meetings

    var body: some View {
        Card(padding: 20) {
            HStack(spacing: 14) {
                if let meeting = meetings.recording {
                    LevelBars(levels: meetings.levels)
                    TimelineView(.periodic(from: meeting.date, by: 1)) { timeline in
                        Text(Format.clock(timeline.date.timeIntervalSince(meeting.date)))
                            .font(.inter(26, .medium)).tracking(-0.9).monospacedDigit()
                    }
                } else {
                    Text("New meeting").font(.inter(20, .medium)).tracking(-0.5)
                }
                Spacer(minLength: 0)
                Button(meetings.recordingID == nil ? "Record" : "Stop") { meetings.toggle() }
                    .buttonStyle(ReliefButton(primary: meetings.recordingID == nil))
            }
            .frame(height: 36)
        }
    }

    private struct LevelBars: View {
        @ObservedObject var levels: MeetingLevels
        var body: some View {
            HStack(spacing: 3) {
                ForEach(levels.values.indices, id: \.self) { i in
                    Capsule().fill(Theme.orange).frame(width: 3.5, height: 5 + 21 * CGFloat(levels.values[i]))
                }
            }
            .frame(height: 26)
            .animation(.easeOut(duration: 0.1), value: levels.values)
            .accessibilityHidden(true)
        }
    }
}

private struct WorkTag: View {
    let work: Meetings.Work
    var body: some View {
        switch work {
        case .transcribing: Tag("Transcribing…")
        case .downloading(let fraction): Tag("Downloading \(Int(fraction * 100))%")
        case .writing: Tag("Writing notes…")
        case .failed: Tag("No notes")
        }
    }
}

private struct MeetingDetail: View {
    let meeting: Meeting
    @ObservedObject var meetings: Meetings
    let isVisible: Bool
    let back: () -> Void
    @State private var showsNotes = true
    @State private var confirmsDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 4) {
                IconButton(icon: "chevron.left", label: "Back", action: back).padding(.leading, -7)
                Spacer()
                CopyButton { showsNotes ? "\(meeting.title)\n\n\(meeting.notes ?? "")" : meeting.transcript }
                IconButton(icon: "trash", label: "Delete") { confirmsDelete = true }
            }
            VStack(alignment: .leading, spacing: 6) {
                TextField("Meeting", text: Binding(get: { meeting.title }, set: { meetings.rename(meeting.id, $0) }))
                    .textFieldStyle(.plain)
                    .font(.inter(26, .medium))
                    .disabled(!isVisible)
                Text("\(Format.day(meeting.date)), \(Format.time(meeting.date)) · \(Format.duration(meeting.duration))")
                    .font(.inter(13)).foregroundStyle(Theme.soft)
            }
            HStack(spacing: 18) {
                choice("Notes", true)
                choice("Transcript", false)
            }
            ScrollView {
                Group {
                    if showsNotes { notes } else { transcript }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.never)
        }
        .confirmationDialog("Delete this meeting?", isPresented: $confirmsDelete) {
            Button("Delete", role: .destructive) {
                back()
                meetings.delete(meeting.id)
            }
        }
    }

    private func choice(_ name: String, _ value: Bool) -> some View {
        Button { showsNotes = value } label: {
            Text(name).font(.inter(14, .medium))
                .foregroundStyle(showsNotes == value ? Theme.ink : Theme.soft)
                .padding(.bottom, 6)
                .overlay(alignment: .bottom) { Theme.orange.frame(height: 2).opacity(showsNotes == value ? 1 : 0) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(showsNotes == value ? .isSelected : [])
    }

    @ViewBuilder private var notes: some View {
        if let text = meeting.notes {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                    let line = line.trimmingCharacters(in: .whitespaces)
                    if line.hasPrefix("#") {
                        Text(line.drop { $0 == "#" || $0 == " " }).font(.inter(15, .semibold)).padding(.top, 10)
                    } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Circle().fill(Theme.orange).frame(width: 5, height: 5).offset(y: -3)
                            Text(line.dropFirst(2)).lineSpacing(3)
                        }
                    } else if !line.isEmpty {
                        Text(line).lineSpacing(3)
                    }
                }
            }
        } else if let work = meetings.work[meeting.id], work != .failed {
            WorkTag(work: work)
        } else {
            Button("Write notes") { meetings.write(meeting.id) }.buttonStyle(ReliefButton())
        }
    }

    private var transcript: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(Array(meeting.lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(Format.clock(line.start)).font(.inter(12)).monospacedDigit().foregroundStyle(Theme.soft)
                        .frame(width: 50, alignment: .leading)
                    Text(line.text).lineSpacing(3)
                }
            }
        }
    }
}

// MARK: Statistiques

private struct StatsPage: View {
    @ObservedObject var stats = Stats.shared
    @ObservedObject var meetings: Meetings

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                figure(stats.words.formatted(.number.locale(Locale(identifier: "en_GB"))), "words")
                figure(Format.duration(stats.secondsSaved), "saved")
                    .help("Compared to typing \(Int(Stats.typingSpeed)) words per minute")
            }
            HStack(spacing: 14) {
                figure("\(stats.streak())", stats.streak() == 1 ? "day in a row" : "days in a row")
                figure(Format.duration(meetings.all.reduce(0) { $0 + $1.duration }), "in meetings")
            }
            Card(padding: 20) { WordsChart(days: stats.last(14)) }
        }
    }

    private func figure(_ value: String, _ name: String) -> some View {
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(value).font(.inter(30, .medium)).tracking(-1.1).lineLimit(1).minimumScaleFactor(0.6)
                Label(name)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Mots dictés par jour. Le survol d'une barre donne le jour et le nombre exact.
private struct WordsChart: View {
    let days: [(date: Date, words: Int)]
    @State private var hovered: Int?
    private static let height: CGFloat = 110

    var body: some View {
        let top = max(1, days.map(\.words).max() ?? 1)
        VStack(alignment: .leading, spacing: 14) {
            Label(hovered.map { "\(Format.full(days[$0].date)) · \(days[$0].words) words" } ?? "Words per day")
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(days.indices, id: \.self) { i in
                    VStack(spacing: 8) {
                        UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
                            .fill(days[i].words == 0 ? Theme.line : Theme.orange)
                            .opacity(hovered == nil || hovered == i ? 1 : 0.45)
                            .frame(width: 20, height: days[i].words == 0 ? 2 : max(4, Self.height * CGFloat(days[i].words) / CGFloat(top)))
                            .frame(height: Self.height, alignment: .bottom)
                        Text(Format.weekday(days[i].date)).font(.inter(11, i == days.count - 1 ? .semibold : .regular))
                            .foregroundStyle(i == days.count - 1 ? Theme.ink : Theme.soft)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hovered = i } else if hovered == i { hovered = nil }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("\(Format.full(days[i].date)), \(days[i].words) words")
                }
            }
        }
    }
}

// MARK: Réglages

private struct SettingsPage: View {
    @ObservedObject var store: Store
    let isVisible: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Label("Shortcut")
                ShortcutCard(store: store, isVisible: isVisible)
                Label("Words").padding(.top, 14)
                WordsCard(store: store, isVisible: isVisible)
                Label("Model").padding(.top, 14)
                ModelCard(store: store)
                Card {
                    VStack(spacing: 14) {
                        Toggle(isOn: $store.usesMacMicrophone) {
                            Text("Always use Mac microphone").frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Theme.line.frame(height: 1)
                        Toggle(isOn: Binding(get: { store.opensAtLogin }, set: { store.setOpensAtLogin($0) })) {
                            Text("Open at login").frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .toggleStyle(.switch)
                }
                .padding(.top, 14)
                Text("Whispr \(Updater.currentVersion)")
                    .font(.inter(12)).foregroundStyle(Theme.soft).padding(.top, 4)
            }
            .padding(.bottom, 28)
        }
        .scrollIndicators(.never)
    }
}

private struct KeyCap: View {
    let name: String
    var body: some View {
        // « ⌘ right » : le symbole en grand, le côté en petit.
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

private struct ShortcutCard: View {
    @ObservedObject var store: Store
    let isVisible: Bool
    @State private var monitor: Any?
    @State private var pressed: [Shortcut.Key] = []
    @State private var hint = ""

    private var isListening: Bool { monitor != nil }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    if isListening, pressed.isEmpty {
                        Text("Press your keys").foregroundStyle(Theme.soft).frame(height: 69)
                    } else {
                        ForEach(isListening ? pressed : store.shortcut.keys, id: \.code) { KeyCap(name: $0.label) }
                    }
                    Spacer(minLength: 0)
                    Button(isListening ? "Cancel" : "Change") { isListening ? stop() : listen() }
                        .buttonStyle(ReliefButton(primary: false))
                }
                Text(hint.isEmpty ? "Hold to talk · Double tap for hands-free · Esc to cancel" : hint)
                    .font(.inter(13))
                    .foregroundStyle(hint.isEmpty ? Theme.soft : Theme.tagInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: isVisible) { stop() }
        .onDisappear(perform: stop)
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
            add(code, Shortcut.functionKeys[code] ?? (code == 49 ? "Space" : character.isEmpty ? "Key \(code)" : character))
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
            hint = "Add fn, ⌥ or ⌃"
        }
    }
}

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

private struct WordsCard: View {
    @ObservedObject var store: Store
    let isVisible: Bool
    @State private var word = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                TextField("New word", text: $word)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .frame(height: 35)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
                    .onSubmit(add)
                    .disabled(!isVisible)
                Button("Add", action: add).buttonStyle(ReliefButton()).disabled(cleaned.isEmpty)
            }
            if !store.words.isEmpty {
                FlowLayout {
                    ForEach(store.words, id: \.self) { item in
                        HStack(spacing: 6) {
                            Text(item).font(.inter(13, .medium)).lineLimit(1)
                            Button { store.words.removeAll { $0 == item } } label: {
                                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                    .frame(width: 18, height: 18).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Delete")
                            .accessibilityLabel("Delete \(item)")
                        }
                        .foregroundStyle(Theme.tagInk)
                        .padding(.leading, 11)
                        .padding(.trailing, 5)
                        .frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.tag))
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

private struct ModelCard: View {
    @ObservedObject var store: Store

    var body: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                ForEach(ModelChoice.allCases) { choice in
                    if choice != ModelChoice.allCases.first { Theme.line.frame(height: 1) }
                    row(choice)
                }
            }
        }
    }

    private func row(_ choice: ModelChoice) -> some View {
        let selected = store.model == choice
        return Button { store.model = choice } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(selected ? Theme.orange : Theme.line)
                VStack(alignment: .leading, spacing: 4) {
                    Text(choice.name).font(.inter(14, .medium))
                    Text("\(choice.detail) · \(choice.memory)").font(.inter(12)).foregroundStyle(Theme.soft)
                }
                Spacer(minLength: 0)
                if selected { status }
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var status: some View {
        switch store.modelState {
        case .downloading(let fraction): Tag("Downloading \(Int(fraction * 100))%")
        case .loading: Tag("Loading…")
        case .ready: EmptyView()
        case .failed(let message):
            Button("Retry") { store.prepareModel() }.buttonStyle(ReliefButton()).help(message)
        }
    }
}

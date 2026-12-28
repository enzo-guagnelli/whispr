import AppKit

/// Colle le texte au curseur, puis remet dans le presse-papiers ce qui s'y trouvait.
@MainActor
enum Paster {
    private static var original: [NSPasteboardItem]?
    private static var restore: Task<Void, Never>?

    static func paste(_ text: String) {
        let board = NSPasteboard.general
        // Deux dictées très rapprochées : le vrai contenu d'origine est déjà mis de côté.
        if restore == nil { original = copyItems(board) }
        restore?.cancel()

        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Convention suivie par les gestionnaires de presse-papiers pour ignorer ce passage.
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        board.writeObjects([item])
        let change = board.changeCount

        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }

        restore = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            // Si autre chose a été copié entre-temps, on n'y touche pas.
            if board.changeCount == change {
                board.clearContents()
                if let original, !original.isEmpty { board.writeObjects(original) }
            }
            original = nil
            restore = nil
        }
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private static func copyItems(_ board: NSPasteboard) -> [NSPasteboardItem] {
        (board.pasteboardItems ?? []).map { source in
            let item = NSPasteboardItem()
            for type in source.types {
                if let data = source.data(forType: type) { item.setData(data, forType: type) }
            }
            return item
        }
    }
}

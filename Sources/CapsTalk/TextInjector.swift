import AppKit
import Carbon
import Foundation

enum TextInjector {
    static func inject(text: String, autoSendMode: AutoSendMode) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let pasteboard = NSPasteboard.general
        let savedItems = snapshotPasteboard(pasteboard)

        pasteboard.clearContents()
        pasteboard.setString(trimmed, forType: .string)

        // Paste with Cmd+V
        postKeyPress(keyCode: CGKeyCode(kVK_ANSI_V), flags: .maskCommand)

        switch autoSendMode {
        case .enter:
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                postKeyPress(keyCode: CGKeyCode(kVK_Return), flags: [])
            }
        case .cmdEnter:
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                postKeyPress(keyCode: CGKeyCode(kVK_Return), flags: .maskCommand)
            }
        case .inputOnly:
            break
        }

        if !savedItems.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                restorePasteboard(pasteboard, items: savedItems)
            }
        }
    }

    private static func postKeyPress(keyCode: CGKeyCode, flags: CGEventFlags) {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        keyDown?.flags = flags
        keyDown?.post(tap: .cgAnnotatedSessionEventTap)

        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        keyUp?.flags = flags
        keyUp?.post(tap: .cgAnnotatedSessionEventTap)
    }

    private static func snapshotPasteboard(_ pasteboard: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        guard let items = pasteboard.pasteboardItems else { return [] }
        return items.map { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type] = data
                }
            }
            return dict
        }
    }

    private static func restorePasteboard(
        _ pasteboard: NSPasteboard,
        items: [[NSPasteboard.PasteboardType: Data]]
    ) {
        pasteboard.clearContents()
        let pbItems: [NSPasteboardItem] = items.map { dict in
            let item = NSPasteboardItem()
            for (type, data) in dict {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(pbItems)
    }
}

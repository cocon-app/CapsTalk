import AppKit
import ApplicationServices
import Carbon
import Foundation

final class DictationController {
    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    static func promptAccessibilityIfNeeded() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Starts macOS built-in Dictation without touching microphone or Speech APIs.
    func startDictation(
        onSynthesizeBegin: @escaping () -> Void,
        onSynthesizeEnd: @escaping () -> Void
    ) {
        if triggerFrontmostDictationMenu(keywords: ["音声入力を開始", "Start Dictation", "ディクテーションを開始"]) {
            return
        }

        // Fallback: synthesize double-press of Fn key (macOS default dictation shortcut)
        onSynthesizeBegin()
        postFnTap()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.postFnTap()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                onSynthesizeEnd()
            }
        }
    }

    /// Stops macOS built-in Dictation cleanly without triggering Fn single-press actions.
    func stopDictationAndSend(
        mode: AutoSendMode,
        delaySeconds: Double,
        onSynthesizeBegin: @escaping () -> Void,
        onSynthesizeEnd: @escaping () -> Void,
        completion: @escaping () -> Void
    ) {
        let stoppedViaMenu = triggerFrontmostDictationMenu(keywords: [
            "音声入力を停止", "Stop Dictation", "ディクテーションを停止",
            "音声入力を開始", "Start Dictation", "ディクテーションを開始"
        ])

        switch mode {
        case .inputOnly:
            if !stoppedViaMenu {
                // Right arrow commits active macOS Dictation cleanly without inserting a newline or sending.
                postKeyPress(keyCode: CGKeyCode(kVK_RightArrow), flags: [])
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                completion()
            }
        case .enter:
            if stoppedViaMenu {
                DispatchQueue.main.asyncAfter(deadline: .now() + delaySeconds) { [weak self] in
                    self?.postKeyPress(keyCode: CGKeyCode(kVK_Return), flags: [])
                    completion()
                }
            } else {
                // First commit active dictation via Right Arrow, then send Enter after a brief pause.
                postKeyPress(keyCode: CGKeyCode(kVK_RightArrow), flags: [])
                DispatchQueue.main.asyncAfter(deadline: .now() + delaySeconds) { [weak self] in
                    self?.postKeyPress(keyCode: CGKeyCode(kVK_Return), flags: [])
                    completion()
                }
            }
        case .cmdEnter:
            if !stoppedViaMenu {
                postKeyPress(keyCode: CGKeyCode(kVK_RightArrow), flags: [])
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delaySeconds) { [weak self] in
                self?.postKeyPress(keyCode: CGKeyCode(kVK_Return), flags: .maskCommand)
                completion()
            }
        }
    }

    // MARK: - Accessibility Menu Trigger

    private func triggerFrontmostDictationMenu(keywords: [String]) -> Bool {
        guard Self.isAccessibilityTrusted,
              let frontApp = NSWorkspace.shared.frontmostApplication else {
            return false
        }

        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        var menuBarValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &menuBarValue) == .success,
              let menuBar = menuBarValue else {
            return false
        }

        let menuBarElement = menuBar as! AXUIElement
        var topItemsValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBarElement, kAXChildrenAttribute as CFString, &topItemsValue) == .success,
              let topItems = topItemsValue as? [AXUIElement] else {
            return false
        }

        for topItem in topItems {
            let title = axTitle(topItem)
            if title == "編集" || title == "Edit" {
                if let targetItem = findMenuItem(in: topItem, matchingAny: keywords) {
                    return AXUIElementPerformAction(targetItem, kAXPressAction as CFString) == .success
                }
            }
        }

        return false
    }

    private func findMenuItem(in parent: AXUIElement, matchingAny keywords: [String]) -> AXUIElement? {
        var childrenValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, kAXChildrenAttribute as CFString, &childrenValue) == .success,
              let children = childrenValue as? [AXUIElement] else {
            return nil
        }

        for child in children {
            let title = axTitle(child)
            if keywords.contains(where: { title.localizedCaseInsensitiveContains($0) }) {
                return child
            }
            if let nested = findMenuItem(in: child, matchingAny: keywords) {
                return nested
            }
        }
        return nil
    }

    private func axTitle(_ element: AXUIElement) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &value) == .success,
              let string = value as? String else {
            return ""
        }
        return string
    }

    // MARK: - Synthetic Key Events

    private func postFnTap() {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }

        if let fnDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Function), keyDown: true) {
            fnDown.type = .flagsChanged
            fnDown.flags = .maskSecondaryFn
            fnDown.post(tap: .cgAnnotatedSessionEventTap)
        }

        if let fnUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Function), keyDown: false) {
            fnUp.type = .flagsChanged
            fnUp.flags = []
            fnUp.post(tap: .cgAnnotatedSessionEventTap)
        }
    }

    private func postKeyPress(keyCode: CGKeyCode, flags: CGEventFlags) {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        keyDown?.flags = flags
        keyDown?.post(tap: .cgAnnotatedSessionEventTap)

        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        keyUp?.flags = flags
        keyUp?.post(tap: .cgAnnotatedSessionEventTap)
    }
}

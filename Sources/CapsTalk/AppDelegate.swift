import AppKit
import Foundation
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let keyMonitor = KeyMonitor()
    private let whisperEngine = WhisperEngine()
    private let hud = RecordingHUD()
    private let onboarding = OnboardingWindowController()

    private var isRecording = false
    private var isTranscribing = false
    private var isHandsFreeLocked = false
    private var pressStartTime: Date?
    private let holdThreshold: TimeInterval = 0.42

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusBar()
        setupCallbacks()

        keyMonitor.start()

        if WhisperEngine.isMicrophoneAuthorized {
            whisperEngine.prepareModel()
        } else {
            WhisperEngine.requestMicrophoneAccess { [weak self] granted in
                if granted {
                    self?.whisperEngine.prepareModel()
                }
            }
        }

        let needsSetup = !WhisperEngine.isMicrophoneAuthorized
            || !TextInjector.isAccessibilityTrusted
            || !KeyMonitor.isInputMonitoringGranted

        if needsSetup {
            onboarding.show(keyMonitor: keyMonitor) { [weak self] in
                if WhisperEngine.isMicrophoneAuthorized {
                    self?.whisperEngine.prepareModel()
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if isRecording {
            whisperEngine.cancelRecording()
        }
        keyMonitor.setCapsLockState(false)
        keyMonitor.stop()
    }

    // MARK: - Setup

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        refreshStatusIcon()

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func setupCallbacks() {
        whisperEngine.onStateChange = { [weak self] state in
            self?.refreshStatusIcon()
            if case let .failed(msg) = state {
                self?.hud.showError("準備エラー: \(msg)")
            }
        }

        whisperEngine.onAudioLevel = { [weak self] level in
            guard let self, self.isRecording else { return }
            self.hud.showRecording(level: level)
        }

        keyMonitor.isRecordingProvider = { [weak self] in
            self?.isRecording ?? false
        }

        keyMonitor.onTriggerDown = { [weak self] in
            self?.handleTriggerDown()
        }

        keyMonitor.onTriggerUp = { [weak self] in
            self?.handleTriggerUp()
        }

        keyMonitor.onCommitWithoutSend = { [weak self] in
            self?.finishRecording(pressEnter: false)
        }
    }

    // MARK: - Caps Lock Flow (Supports both tap-toggle and press-and-hold seamlessly)

    private func handleTriggerDown() {
        if isTranscribing {
            hud.showTranscribing()
            return
        }

        if isRecording {
            if isHandsFreeLocked {
                finishRecording(pressEnter: true)
            }
            return
        }

        pressStartTime = Date()
        isHandsFreeLocked = false
        beginRecording()
    }

    private func handleTriggerUp() {
        guard isRecording else { return }

        if isHandsFreeLocked {
            keyMonitor.forceTurnOnCapsLockLED { [weak self] in self?.isRecording ?? false }
            return
        }

        let elapsed = Date().timeIntervalSince(pressStartTime ?? Date())
        if elapsed < holdThreshold {
            isHandsFreeLocked = true
            keyMonitor.forceTurnOnCapsLockLED { [weak self] in self?.isRecording ?? false }
        } else {
            finishRecording(pressEnter: true)
        }
    }

    // MARK: - Recording Lifecycle

    private func beginRecording() {
        guard !isRecording else { return }

        guard TextInjector.isAccessibilityTrusted else {
            keyMonitor.resetTriggerState()
            isHandsFreeLocked = false
            pressStartTime = nil
            hud.showError("アクセシビリティ権限を許可してください")
            return
        }

        if let errorMsg = whisperEngine.startRecording() {
            keyMonitor.resetTriggerState()
            isHandsFreeLocked = false
            pressStartTime = nil
            hud.showError(errorMsg)
            return
        }

        isRecording = true
        playFeedbackSound(named: "Tink")
        hud.showRecording(level: 0.15, resetTimer: true)
        keyMonitor.forceTurnOnCapsLockLED { [weak self] in self?.isRecording ?? false }
        refreshStatusIcon()
    }

    private func finishRecording(pressEnter: Bool) {
        guard isRecording else { return }
        isRecording = false
        isHandsFreeLocked = false
        pressStartTime = nil

        keyMonitor.forceTurnOffCapsLockLED { [weak self] in self?.isRecording ?? false }

        let shiftHeld = !pressEnter || NSEvent.modifierFlags.contains(.shift)
        let shouldSend = !shiftHeld
        let doneLabel = shouldSend ? "送信" : "編集"

        isTranscribing = true
        playFeedbackSound(named: "Pop")
        hud.showTranscribing()
        refreshStatusIcon()

        whisperEngine.stopAndTranscribe(language: "ja") { [weak self] result in
            guard let self else { return }
            self.isTranscribing = false
            self.refreshStatusIcon()

            switch result {
            case let .success(text):
                if !text.isEmpty {
                    TextInjector.inject(text: text, pressEnter: shouldSend)
                    self.hud.showSent(label: doneLabel)
                } else {
                    self.hud.hide()
                }
            case let .failure(error):
                self.hud.showError("文字起こしエラー: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Menu Bar (Pure & Zero-Choice)

    private func refreshStatusIcon() {
        guard let button = statusItem?.button else { return }
        let symbolName: String
        let tint: NSColor?

        if isRecording {
            symbolName = "mic.circle.fill"
            tint = .systemGreen
        } else if isTranscribing {
            symbolName = "ellipsis.circle.fill"
            tint = .systemCyan
        } else {
            symbolName = "mic"
            tint = nil
        }

        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "CapsTalk")
        image?.isTemplate = (tint == nil)
        button.image = image
        button.contentTintColor = tint
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let allOK = WhisperEngine.isMicrophoneAuthorized
            && TextInjector.isAccessibilityTrusted
            && KeyMonitor.isInputMonitoringGranted

        if !allOK {
            let setupItem = NSMenuItem(title: "⚠️ 初期設定を完了する…", action: #selector(openOnboarding), keyEquivalent: "")
            setupItem.target = self
            menu.addItem(setupItem)
            menu.addItem(.separator())
        }

        let statusText: String
        if isRecording {
            statusText = "● 聞き取り中…"
        } else if isTranscribing {
            statusText = "文字にしています…"
        } else {
            statusText = "Caps Lock で話す（\(whisperEngine.state.statusLabel)）"
        }

        let status = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())

        for line in [
            "Caps   話す・送信",
            "Shift  送信せず編集"
        ] {
            let item = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let loginItem = NSMenuItem(title: "ログイン時に起動", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        menu.addItem(loginItem)

        let webItem = NSMenuItem(title: "CapsTalk 公式サイトを開く", action: #selector(openWebsite), keyEquivalent: "")
        webItem.target = self
        menu.addItem(webItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "終了", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Actions

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            hud.showError("ログイン起動の変更に失敗: \(error.localizedDescription)")
        }
    }

    @objc private func openOnboarding() {
        onboarding.show(keyMonitor: keyMonitor) { [weak self] in
            if WhisperEngine.isMicrophoneAuthorized {
                self?.whisperEngine.prepareModel()
            }
        }
    }

    @objc private func openWebsite() {
        if let url = URL(string: "https://cocon-app.github.io/CapsTalk/") {
            NSWorkspace.shared.open(url)
        }
    }

    private func playFeedbackSound(named name: String) {
        guard let sound = NSSound(named: NSSound.Name(name)) else { return }
        sound.volume = 0.25
        sound.play()
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}

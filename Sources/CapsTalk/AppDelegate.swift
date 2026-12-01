import AppKit
import Foundation
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let keyMonitor = KeyMonitor()
    private let dictation = DictationController()
    private let whisperEngine = WhisperEngine()
    private let hud = RecordingHUD()
    private let onboarding = OnboardingWindowController()
    private let settings = AppSettings.shared

    private var isRecording = false
    private var isTranscribing = false
    private var isHandsFreeLocked = false
    private var pressStartTime: Date?
    private var lastTranscript: String = ""
    private let hybridHoldThreshold: TimeInterval = 0.32

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusBar()
        setupCallbacks()

        keyMonitor.start()

        if settings.speechBackend == .whisperKit {
            WhisperEngine.requestMicrophoneAccess { [weak self] granted in
                guard let self else { return }
                if granted {
                    self.whisperEngine.prepareModel(self.settings.whisperModel)
                }
            }
        }

        let needsSetup = !DictationController.isAccessibilityTrusted
            || (settings.triggerKey == .capsLock && !keyMonitor.inputMonitoringGranted)
        if needsSetup {
            onboarding.show(keyMonitor: keyMonitor)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if isRecording && settings.speechBackend == .whisperKit {
            whisperEngine.cancelRecording()
        }
        if settings.triggerKey == .capsLock {
            keyMonitor.setCapsLockState(false)
        }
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
        settings.onChange = { [weak self] in
            self?.refreshStatusIcon()
        }

        whisperEngine.onStateChange = { [weak self] state in
            self?.refreshStatusIcon()
            if case let .failed(msg) = state {
                self?.hud.showError("WhisperKit エラー: \(msg)")
            }
        }

        whisperEngine.onAudioLevel = { [weak self] level in
            guard let self, self.isRecording, self.settings.speechBackend == .whisperKit else { return }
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

        keyMonitor.onCancel = { [weak self] in
            self?.cancelPushToTalk()
        }

        keyMonitor.onCommitWithoutSend = { [weak self] in
            self?.finishPushToTalk(forceInputOnly: true)
        }
    }

    // MARK: - Trigger State Machine (Hold / Toggle / Hybrid)

    private func handleTriggerDown() {
        if isTranscribing {
            hud.showTranscribing()
            return
        }

        if isRecording {
            if isHandsFreeLocked || settings.inputMode == .toggle {
                finishPushToTalk()
            }
            return
        }

        pressStartTime = Date()
        isHandsFreeLocked = (settings.inputMode == .toggle)
        beginPushToTalk()
    }

    private func handleTriggerUp() {
        guard isRecording else { return }

        switch settings.inputMode {
        case .hold:
            finishPushToTalk()
        case .toggle:
            if settings.triggerKey == .capsLock {
                keyMonitor.forceTurnOnCapsLockLED { [weak self] in self?.isRecording ?? false }
            }
        case .hybrid:
            if isHandsFreeLocked {
                if settings.triggerKey == .capsLock {
                    keyMonitor.forceTurnOnCapsLockLED { [weak self] in self?.isRecording ?? false }
                }
                break
            }
            let elapsed = Date().timeIntervalSince(pressStartTime ?? Date())
            if elapsed < hybridHoldThreshold {
                isHandsFreeLocked = true
                if settings.triggerKey == .capsLock {
                    keyMonitor.forceTurnOnCapsLockLED { [weak self] in self?.isRecording ?? false }
                }
            } else {
                finishPushToTalk()
            }
        }
    }

    // MARK: - Push-to-Talk Lifecycle

    private func beginPushToTalk() {
        guard !isRecording else { return }

        guard DictationController.isAccessibilityTrusted else {
            keyMonitor.resetTriggerState()
            isHandsFreeLocked = false
            pressStartTime = nil
            hud.showError("アクセシビリティ権限を許可してください")
            return
        }

        keyMonitor.retryHIDOpenIfNeeded()

        switch settings.speechBackend {
        case .whisperKit:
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
            if settings.triggerKey == .capsLock {
                keyMonitor.forceTurnOnCapsLockLED { [weak self] in self?.isRecording ?? false }
            }
            refreshStatusIcon()

        case .macOSDictation:
            isRecording = true
            playFeedbackSound(named: "Tink")
            hud.showRecording(level: 0.35, resetTimer: true)
            if settings.triggerKey == .capsLock {
                keyMonitor.forceTurnOnCapsLockLED { [weak self] in self?.isRecording ?? false }
            }
            refreshStatusIcon()
            dictation.startDictation(
                onSynthesizeBegin: { [weak self] in
                    self?.keyMonitor.ignoreSyntheticEvents = true
                },
                onSynthesizeEnd: { [weak self] in
                    self?.keyMonitor.ignoreSyntheticEvents = false
                }
            )
        }
    }

    private func finishPushToTalk(forceInputOnly: Bool = false) {
        guard isRecording else { return }
        isRecording = false
        isHandsFreeLocked = false
        pressStartTime = nil

        if settings.triggerKey == .capsLock {
            keyMonitor.forceTurnOffCapsLockLED { [weak self] in self?.isRecording ?? false }
        }

        let shiftHeld = forceInputOnly || NSEvent.modifierFlags.contains(.shift)
        let mode: AutoSendMode = shiftHeld ? .inputOnly : settings.autoSendMode
        let doneLabel = (mode == .inputOnly) ? "編集" : "送信"

        switch settings.speechBackend {
        case .whisperKit:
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
                        self.lastTranscript = text
                        TextInjector.inject(text: text, autoSendMode: mode)
                        self.hud.showSent(label: doneLabel)
                    } else {
                        self.hud.hide()
                    }
                case let .failure(error):
                    self.hud.showError("文字起こしエラー: \(error.localizedDescription)")
                }
            }

        case .macOSDictation:
            playFeedbackSound(named: "Pop")
            hud.showTranscribing()
            refreshStatusIcon()
            let delay = settings.sendDelay.seconds
            dictation.stopDictationAndSend(
                mode: mode,
                delaySeconds: delay,
                onSynthesizeBegin: { [weak self] in
                    self?.keyMonitor.ignoreSyntheticEvents = true
                },
                onSynthesizeEnd: { [weak self] in
                    self?.keyMonitor.ignoreSyntheticEvents = false
                },
                completion: { [weak self] in
                    self?.hud.showSent(label: doneLabel)
                }
            )
        }
    }

    private func cancelPushToTalk() {
        guard isRecording else { return }
        isRecording = false
        isHandsFreeLocked = false
        pressStartTime = nil

        if settings.speechBackend == .whisperKit {
            whisperEngine.cancelRecording()
        }

        if settings.triggerKey == .capsLock {
            keyMonitor.forceTurnOffCapsLockLED { [weak self] in self?.isRecording ?? false }
        }

        refreshStatusIcon()
        hud.showCancelled()
    }

    // MARK: - Menu Bar

    private func refreshStatusIcon() {
        guard let button = statusItem?.button else { return }
        let symbolName: String
        let tint: NSColor?

        if isRecording {
            symbolName = "mic.circle.fill"
            tint = (settings.hudAccent == .green) ? .systemGreen : .systemRed
        } else if isTranscribing {
            symbolName = "ellipsis.circle.fill"
            tint = .systemBlue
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

        let allOK = DictationController.isAccessibilityTrusted
            && (settings.triggerKey != .capsLock || keyMonitor.inputMonitoringGranted)

        if !allOK {
            let setupItem = NSMenuItem(title: "⚠️ 権限をセットアップ…", action: #selector(openOnboarding), keyEquivalent: "")
            setupItem.target = self
            menu.addItem(setupItem)
            menu.addItem(.separator())
        }

        let statusText: String
        if isRecording {
            statusText = "● 録音中…"
        } else if isTranscribing {
            statusText = "文字起こし中…"
        } else if settings.speechBackend == .whisperKit {
            statusText = "WhisperKit — \(whisperEngine.state.statusLabel)"
        } else {
            statusText = "\(settings.triggerKey.displayName)（\(settings.inputMode.displayName)）"
        }

        let status = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())

        // Engine selector submenu
        let engineMenu = NSMenu()
        for backend in SpeechBackend.allCases {
            let item = NSMenuItem(title: backend.displayName, action: #selector(selectSpeechBackend(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = backend.rawValue
            item.state = (settings.speechBackend == backend) ? .on : .off
            engineMenu.addItem(item)
        }
        let engineRoot = NSMenuItem(title: "音声エンジン: \(settings.speechBackend.shortName)", action: nil, keyEquivalent: "")
        engineRoot.submenu = engineMenu
        menu.addItem(engineRoot)

        // Whisper model selector (only when WhisperKit is active)
        if settings.speechBackend == .whisperKit {
            let modelMenu = NSMenu()
            for model in WhisperModelPreset.allCases {
                let item = NSMenuItem(title: model.displayName, action: #selector(selectWhisperModel(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = model.rawValue
                item.state = (settings.whisperModel == model) ? .on : .off
                modelMenu.addItem(item)
            }
            let modelRoot = NSMenuItem(title: "モデル: \(settings.whisperModel.displayName)", action: nil, keyEquivalent: "")
            modelRoot.submenu = modelMenu
            menu.addItem(modelRoot)
        }

        menu.addItem(.separator())

        // Input Mode submenu
        let modeMenu = NSMenu()
        for mode in InputMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(selectInputMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (settings.inputMode == mode) ? .on : .off
            modeMenu.addItem(item)
        }
        let modeRoot = NSMenuItem(title: "押し方: \(settings.inputMode.displayName)", action: nil, keyEquivalent: "")
        modeRoot.submenu = modeMenu
        menu.addItem(modeRoot)

        // Release / stop action submenu
        let sendMenu = NSMenu()
        for mode in AutoSendMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(selectAutoSendMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (settings.autoSendMode == mode) ? .on : .off
            sendMenu.addItem(item)
        }
        let sendRoot = NSMenuItem(title: "終了時: \(settings.autoSendMode.displayName)", action: nil, keyEquivalent: "")
        sendRoot.submenu = sendMenu
        menu.addItem(sendRoot)

        // Key selector submenu
        let keyMenu = NSMenu()
        for key in TriggerKey.allCases {
            let item = NSMenuItem(title: key.displayName, action: #selector(selectTriggerKey(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = key.rawValue
            item.state = (settings.triggerKey == key) ? .on : .off
            keyMenu.addItem(item)
        }
        let keyRoot = NSMenuItem(title: "キー: \(settings.triggerKey.displayName)", action: nil, keyEquivalent: "")
        keyRoot.submenu = keyMenu
        menu.addItem(keyRoot)

        // HUD appearance submenu
        let hudMenu = NSMenu()
        for pos in HUDPosition.allCases {
            let item = NSMenuItem(title: pos.displayName, action: #selector(selectHUDPosition(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = pos.rawValue
            item.state = (settings.hudPosition == pos) ? .on : .off
            hudMenu.addItem(item)
        }
        hudMenu.addItem(.separator())
        for accent in HUDAccent.allCases {
            let item = NSMenuItem(title: accent.displayName, action: #selector(selectHUDAccent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = accent.rawValue
            item.state = (settings.hudAccent == accent) ? .on : .off
            hudMenu.addItem(item)
        }
        let hudRoot = NSMenuItem(title: "インジケータ表示", action: nil, keyEquivalent: "")
        hudRoot.submenu = hudMenu
        menu.addItem(hudRoot)

        menu.addItem(.separator())

        if !lastTranscript.isEmpty {
            let copyItem = NSMenuItem(title: "直前のテキストをコピー", action: #selector(copyLastTranscript), keyEquivalent: "")
            copyItem.target = self
            menu.addItem(copyItem)
        }

        let loginItem = NSMenuItem(title: "ログイン時に起動", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())

        let hintItem = NSMenuItem(title: "Caps: 送信  /  Shift: 編集", action: nil, keyEquivalent: "")
        hintItem.isEnabled = false
        menu.addItem(hintItem)

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let aboutMenu = NSMenu()
        let webItem = NSMenuItem(title: "Webサイトを開く", action: #selector(openWebsite), keyEquivalent: "")
        webItem.target = self
        aboutMenu.addItem(webItem)

        let ghItem = NSMenuItem(title: "GitHub を開く", action: #selector(openGitHub), keyEquivalent: "")
        ghItem.target = self
        aboutMenu.addItem(ghItem)

        aboutMenu.addItem(.separator())

        let guideItem = NSMenuItem(title: "初期設定ガイド…", action: #selector(openOnboarding), keyEquivalent: "")
        guideItem.target = self
        aboutMenu.addItem(guideItem)

        let aboutRoot = NSMenuItem(title: "CapsTalk v\(version)", action: nil, keyEquivalent: "")
        aboutRoot.submenu = aboutMenu
        menu.addItem(aboutRoot)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "終了", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Actions

    @objc private func selectSpeechBackend(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let backend = SpeechBackend(rawValue: raw) else { return }
        settings.speechBackend = backend
        if backend == .whisperKit {
            WhisperEngine.requestMicrophoneAccess { [weak self] granted in
                guard let self, granted else { return }
                self.whisperEngine.prepareModel(self.settings.whisperModel)
            }
        }
    }

    @objc private func selectWhisperModel(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let model = WhisperModelPreset(rawValue: raw) else { return }
        settings.whisperModel = model
        whisperEngine.prepareModel(model)
    }

    @objc private func selectInputMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = InputMode(rawValue: raw) else { return }
        settings.inputMode = mode
    }

    @objc private func selectTriggerKey(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let key = TriggerKey(rawValue: raw) else { return }
        settings.triggerKey = key
    }

    @objc private func selectAutoSendMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = AutoSendMode(rawValue: raw) else { return }
        settings.autoSendMode = mode
    }

    @objc private func selectHUDPosition(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let pos = HUDPosition(rawValue: raw) else { return }
        settings.hudPosition = pos
    }

    @objc private func selectHUDAccent(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let accent = HUDAccent(rawValue: raw) else { return }
        settings.hudAccent = accent
    }

    @objc private func copyLastTranscript() {
        guard !lastTranscript.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(lastTranscript, forType: .string)
        hud.showSent(label: "コピー完了")
    }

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
        onboarding.show(keyMonitor: keyMonitor)
    }

    @objc private func openWebsite() {
        if let url = URL(string: "https://play.cocon-app.co.jp/capstalk/") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openGitHub() {
        if let url = URL(string: "https://github.com/cocon-app/CapsTalk") {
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

import AppKit
import AVFoundation
import SwiftUI

final class OnboardingViewModel: ObservableObject {
    @Published var microphoneGranted: Bool
    @Published var accessibilityGranted: Bool
    @Published var inputMonitoringGranted: Bool

    private let keyMonitor: KeyMonitor
    private var timer: Timer?
    var onComplete: ((_ needsRelaunch: Bool) -> Void)?

    init(keyMonitor: KeyMonitor) {
        self.keyMonitor = keyMonitor
        self.microphoneGranted = WhisperEngine.isMicrophoneAuthorized
        self.accessibilityGranted = TextInjector.isAccessibilityTrusted
        self.inputMonitoringGranted = KeyMonitor.isInputMonitoringGranted
    }

    var isReady: Bool {
        microphoneGranted && accessibilityGranted && inputMonitoringGranted
    }

    var needsRelaunchToApplyInputMonitoring: Bool {
        inputMonitoringGranted && !keyMonitor.inputMonitoringGrantedAtLaunch
    }

    func startPolling() {
        refreshPermissions()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            self?.refreshPermissions()
        }
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    func refreshPermissions() {
        let mic = WhisperEngine.isMicrophoneAuthorized
        let ax = TextInjector.isAccessibilityTrusted
        let input = KeyMonitor.isInputMonitoringGranted

        if microphoneGranted != mic { microphoneGranted = mic }
        if accessibilityGranted != ax { accessibilityGranted = ax }
        if inputMonitoringGranted != input {
            inputMonitoringGranted = input
            if input {
                keyMonitor.restartHIDManagerIfNeeded()
            }
        }
    }

    func requestMicrophone() {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        if status == .notDetermined {
            WhisperEngine.requestMicrophoneAccess { [weak self] _ in
                self?.refreshPermissions()
            }
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    func openAccessibilitySettings() {
        TextInjector.promptAccessibilityIfNeeded()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func openInputMonitoringSettings() {
        KeyMonitor.requestInputMonitoringAccess()
    }
}

private struct OnboardingView: View {
    @ObservedObject var vm: OnboardingViewModel

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.primary.opacity(0.16), lineWidth: 1)
                        )
                        .frame(width: 112, height: 64)

                    Circle()
                        .fill(vm.isReady ? Color.green : Color.orange)
                        .shadow(color: (vm.isReady ? Color.green : Color.orange).opacity(0.7), radius: 5)
                        .frame(width: 8, height: 8)
                        .padding(10)

                    HStack(spacing: 6) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 16, weight: .semibold))
                        Text("Caps")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                    }
                    .frame(width: 112, height: 64)
                }

                Text("CapsTalk")
                    .font(.system(size: 20, weight: .bold))

                Text("Caps Lock で話して、そのまま送信。")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            }
            .padding(.top, 4)

            VStack(spacing: 8) {
                MinimalPermissionRow(
                    title: "マイク",
                    granted: vm.microphoneGranted,
                    action: { vm.requestMicrophone() }
                )

                MinimalPermissionRow(
                    title: "アクセシビリティ",
                    granted: vm.accessibilityGranted,
                    action: { vm.openAccessibilitySettings() }
                )

                MinimalPermissionRow(
                    title: "入力監視",
                    granted: vm.inputMonitoringGranted,
                    action: { vm.openInputMonitoringSettings() }
                )
            }

            Button(action: {
                vm.onComplete?(vm.needsRelaunchToApplyInputMonitoring)
            }) {
                Text(vm.isReady
                     ? (vm.needsRelaunchToApplyInputMonitoring ? "完了してはじめる" : "はじめる")
                     : "あとで")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .tint(vm.isReady ? .accentColor : .secondary)
        }
        .padding(24)
        .frame(width: 340)
        .onAppear { vm.startPolling() }
        .onDisappear { vm.stopPolling() }
    }
}

private struct MinimalPermissionRow: View {
    let title: String
    let granted: Bool
    let action: () -> Void

    var body: some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 17))
                .foregroundColor(granted ? .green : .orange)

            Text(title)
                .font(.system(size: 13, weight: .medium))

            Spacer()

            if granted {
                Text("OK")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.green)
            } else {
                Button("許可する", action: action)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }
}

final class OnboardingWindowController {
    private var window: NSWindow?
    private var viewModel: OnboardingViewModel?

    func show(keyMonitor: KeyMonitor, onReady: @escaping () -> Void) {
        if let existing = window, existing.isVisible {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let vm = OnboardingViewModel(keyMonitor: keyMonitor)
        vm.onComplete = { [weak self] needsRelaunch in
            self?.close()
            if needsRelaunch {
                Self.relaunchApp()
            } else {
                onReady()
            }
        }
        viewModel = vm

        let hosting = NSHostingView(rootView: OnboardingView(vm: vm))
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 350),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "CapsTalk"
        win.isReleasedWhenClosed = false
        win.contentView = hosting
        win.center()

        window = win
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    func close() {
        viewModel?.stopPolling()
        window?.close()
    }

    private static func relaunchApp() {
        let bundleURL = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}

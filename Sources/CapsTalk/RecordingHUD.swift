import AppKit
import SwiftUI

enum HUDPhase {
    case hidden
    case recording(level: Float, elapsed: Int)
    case transcribing
    case sent(label: String)
    case cancelled
    case info(String)
}

final class HUDState: ObservableObject {
    @Published var phase: HUDPhase = .hidden
}

private struct MiniWaveform: View {
    let level: Float
    let color: Color
    @State private var tick: Int = 0
    private let baseWeights: [CGFloat] = [0.45, 0.78, 1.0, 0.9, 0.65, 0.85, 0.45]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<baseWeights.count, id: \.self) { idx in
                let jitter = CGFloat(((tick + idx * 3) % 5)) * 0.08
                let dynamic = min(1.0, max(0.08, CGFloat(level) * (baseWeights[idx] + jitter)))
                let barHeight = max(4, min(20, 4 + dynamic * 16))
                Capsule()
                    .fill(color)
                    .frame(width: 3, height: barHeight)
                    .animation(.easeOut(duration: 0.06), value: level)
            }
        }
        .frame(height: 20)
        .onChange(of: level) { _, _ in
            tick &+= 1
        }
    }
}

private struct HUDContentView: View {
    @ObservedObject var state: HUDState

    private var accentColor: Color {
        AppSettings.shared.hudAccent == .green ? Color(red: 0.22, green: 0.92, blue: 0.45) : Color.red
    }

    var body: some View {
        Group {
            switch state.phase {
            case .hidden:
                EmptyView()

            case let .recording(level, elapsed):
                HStack(spacing: 9) {
                    Circle()
                        .fill(accentColor)
                        .shadow(color: accentColor.opacity(0.8), radius: 4)
                        .frame(width: 8, height: 8)
                    MiniWaveform(level: level, color: accentColor)
                    Text(String(format: "%d:%02d", elapsed / 60, elapsed % 60))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.9))
                    Text("Caps 送信 · Shift 編集")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.45))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(pillBackground(border: accentColor.opacity(0.5)))

            case .transcribing:
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.mini)
                        .colorScheme(.dark)
                    Text("変換中…")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(pillBackground(border: Color.blue.opacity(0.45)))

            case let .sent(label):
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(.green)
                    Text(label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(pillBackground(border: Color.green.opacity(0.45)))

            case .cancelled:
                HStack(spacing: 6) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                    Text("キャンセル")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(pillBackground(border: Color.white.opacity(0.18)))

            case let .info(message):
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.orange)
                    Text(message)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(pillBackground(border: Color.orange.opacity(0.45)))
            }
        }
        .fixedSize(horizontal: true, vertical: true)
    }

    private func pillBackground(border: Color) -> some View {
        Capsule()
            .fill(Color.black.opacity(0.88))
            .overlay(
                Capsule()
                    .stroke(border, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.32), radius: 10, x: 0, y: 4)
    }
}

final class RecordingHUD {
    private let state = HUDState()
    private var panel: NSPanel?
    private var hideWorkItem: DispatchWorkItem?
    private var recordingStartDate: Date?

    func showRecording(level: Float = 0.15, resetTimer: Bool = false) {
        hideWorkItem?.cancel()
        if resetTimer || recordingStartDate == nil {
            recordingStartDate = Date()
        }
        let elapsed = Int(Date().timeIntervalSince(recordingStartDate ?? Date()))
        state.phase = .recording(level: level, elapsed: max(0, elapsed))
        presentPanel()
    }

    func showTranscribing() {
        hideWorkItem?.cancel()
        recordingStartDate = nil
        state.phase = .transcribing
        presentPanel()
    }

    func showSent(label: String = "送信") {
        state.phase = .sent(label: label)
        presentPanel()
        scheduleHide(after: 0.45)
    }

    func showCancelled() {
        state.phase = .cancelled
        presentPanel()
        scheduleHide(after: 0.45)
    }

    func showError(_ message: String) {
        state.phase = .info(message)
        presentPanel()
        scheduleHide(after: 2.2)
    }

    func hide() {
        hideWorkItem?.cancel()
        state.phase = .hidden
        panel?.orderOut(nil)
    }

    private func scheduleHide(after seconds: TimeInterval) {
        hideWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.hide()
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func presentPanel() {
        if panel == nil {
            let hosting = NSHostingView(rootView: HUDContentView(state: state))
            let newPanel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 180, height: 34),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            newPanel.isOpaque = false
            newPanel.backgroundColor = .clear
            newPanel.hasShadow = false
            newPanel.level = .statusBar
            newPanel.ignoresMouseEvents = true
            newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            newPanel.contentView = hosting
            panel = newPanel
        }

        guard let panel else { return }
        if let hosting = panel.contentView {
            let fitting = hosting.fittingSize
            panel.setContentSize(NSSize(width: max(fitting.width, 96), height: max(fitting.height, 32)))
        }

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let x = visible.midX - panel.frame.width / 2
            let y: CGFloat
            switch AppSettings.shared.hudPosition {
            case .bottom:
                y = visible.minY + 10
            case .top:
                y = visible.maxY - panel.frame.height - 10
            }
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        panel.orderFrontRegardless()
    }
}

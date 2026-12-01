import AppKit
import Combine
import SwiftUI

enum HUDPhase: Equatable {
    case hidden
    case recording(level: Float, elapsed: Int)
    case transcribing
    case sent(label: String)
    case cancelled
    case info(String)
}

final class HUDState: ObservableObject {
    @Published var phase: HUDPhase = .hidden
    @Published var visible: Bool = false
}

private struct BreathingDot: View {
    let color: Color
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.42))
                .frame(width: pulse ? 16 : 8, height: pulse ? 16 : 8)
                .opacity(pulse ? 0.0 : 0.75)
            Circle()
                .fill(color)
                .shadow(color: color.opacity(0.9), radius: 5)
                .frame(width: 8, height: 8)
        }
        .frame(width: 16, height: 16)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: false)) {
                pulse = true
            }
        }
    }
}

private struct MiniWaveform: View {
    let level: Float
    let color: Color
    @State private var tick: Int = 0
    private let baseWeights: [CGFloat] = [0.42, 0.76, 1.0, 0.92, 0.68, 0.84, 0.45]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<baseWeights.count, id: \.self) { idx in
                let jitter = CGFloat(((tick + idx * 3) % 5)) * 0.08
                let dynamic = min(1.0, max(0.08, CGFloat(level) * (baseWeights[idx] + jitter)))
                let barHeight = max(4, min(20, 4 + dynamic * 16))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [color, color.opacity(0.7)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 3, height: barHeight)
                    .animation(.spring(response: 0.14, dampingFraction: 0.65), value: level)
            }
        }
        .frame(height: 20)
        .onChange(of: level) { _, _ in
            tick &+= 1
        }
    }
}

private struct TranscribingDots: View {
    let color: Color
    @State private var step = 0
    private let timer = Timer.publish(every: 0.22, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { idx in
                let active = (step % 3) == idx
                Circle()
                    .fill(color.opacity(active ? 1.0 : 0.3))
                    .frame(width: active ? 6.5 : 5, height: active ? 6.5 : 5)
                    .offset(y: active ? -2 : 0)
                    .animation(.spring(response: 0.22, dampingFraction: 0.6), value: step)
            }
        }
        .frame(height: 14)
        .onReceive(timer) { _ in
            step &+= 1
        }
    }
}

private struct PopCheckmark: View {
    let color: Color
    @State private var popped = false

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(color)
            .scaleEffect(popped ? 1.0 : 0.4)
            .opacity(popped ? 1.0 : 0.0)
            .onAppear {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.55)) {
                    popped = true
                }
            }
    }
}

private struct HUDContentView: View {
    @ObservedObject var state: HUDState

    private var accentColor: Color {
        AppSettings.shared.hudAccent == .green
            ? Color(red: 0.22, green: 0.92, blue: 0.45)
            : Color.red
    }

    private var isBottom: Bool {
        AppSettings.shared.hudPosition == .bottom
    }

    var body: some View {
        Group {
            switch state.phase {
            case .hidden:
                EmptyView()

            case let .recording(level, elapsed):
                HStack(spacing: 8) {
                    BreathingDot(color: accentColor)
                    MiniWaveform(level: level, color: accentColor)
                    Text(String(format: "%d:%02d", elapsed / 60, elapsed % 60))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.92))
                    Text("Shiftで編集")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.48))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(pillBackground(border: accentColor.opacity(0.55), glow: accentColor.opacity(0.22)))

            case .transcribing:
                HStack(spacing: 9) {
                    TranscribingDots(color: Color.cyan)
                    Text("変換中")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white.opacity(0.92))
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 8)
                .background(pillBackground(border: Color.cyan.opacity(0.5), glow: Color.cyan.opacity(0.18)))

            case let .sent(label):
                HStack(spacing: 6) {
                    PopCheckmark(color: Color(red: 0.22, green: 0.92, blue: 0.45))
                    Text(label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(pillBackground(border: Color.green.opacity(0.6), glow: Color.green.opacity(0.22)))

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
        .scaleEffect(state.visible ? 1.0 : 0.9)
        .offset(y: state.visible ? 0 : (isBottom ? 10 : -10))
        .opacity(state.visible ? 1.0 : 0.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.74), value: state.visible)
        .animation(.spring(response: 0.22, dampingFraction: 0.8), value: state.phase)
    }

    private func pillBackground(border: Color, glow: Color = Color.black.opacity(0.38)) -> some View {
        Capsule()
            .fill(Color.black.opacity(0.88))
            .overlay(
                Capsule()
                    .stroke(border, lineWidth: 1)
            )
            .shadow(color: glow, radius: 12, x: 0, y: 4)
    }
}

final class RecordingHUD {
    private let state = HUDState()
    private var panel: NSPanel?
    private var hideWorkItem: DispatchWorkItem?
    private var orderOutWorkItem: DispatchWorkItem?
    private var recordingStartDate: Date?

    func showRecording(level: Float = 0.15, resetTimer: Bool = false) {
        hideWorkItem?.cancel()
        orderOutWorkItem?.cancel()
        if resetTimer || recordingStartDate == nil {
            recordingStartDate = Date()
        }
        let elapsed = Int(Date().timeIntervalSince(recordingStartDate ?? Date()))
        state.phase = .recording(level: level, elapsed: max(0, elapsed))
        presentPanel()
    }

    func showTranscribing() {
        hideWorkItem?.cancel()
        orderOutWorkItem?.cancel()
        recordingStartDate = nil
        state.phase = .transcribing
        presentPanel()
    }

    func showSent(label: String = "送信") {
        orderOutWorkItem?.cancel()
        state.phase = .sent(label: label)
        presentPanel()
        scheduleHide(after: 0.55)
    }

    func showCancelled() {
        orderOutWorkItem?.cancel()
        state.phase = .cancelled
        presentPanel()
        scheduleHide(after: 0.45)
    }

    func showError(_ message: String) {
        orderOutWorkItem?.cancel()
        state.phase = .info(message)
        presentPanel()
        scheduleHide(after: 2.2)
    }

    func hide() {
        hideWorkItem?.cancel()
        orderOutWorkItem?.cancel()
        state.visible = false
        let item = DispatchWorkItem { [weak self] in
            self?.state.phase = .hidden
            self?.panel?.orderOut(nil)
        }
        orderOutWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: item)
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
                contentRect: NSRect(x: 0, y: 0, width: 260, height: 42),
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
            panel.setContentSize(NSSize(width: max(fitting.width + 16, 110), height: max(fitting.height + 10, 42)))
        }

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let x = visible.midX - panel.frame.width / 2
            let y: CGFloat
            switch AppSettings.shared.hudPosition {
            case .bottom:
                y = visible.minY + 6
            case .top:
                y = visible.maxY - panel.frame.height - 6
            }
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        panel.orderFrontRegardless()
        if !state.visible {
            DispatchQueue.main.async { [weak self] in
                self?.state.visible = true
            }
        }
    }
}

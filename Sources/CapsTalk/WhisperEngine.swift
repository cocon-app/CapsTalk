import AVFoundation
import Foundation
import WhisperKit

enum WhisperModelState: Equatable {
    case idle
    case loading(String)
    case ready(String)
    case failed(String)

    var statusLabel: String {
        switch self {
        case .idle: return "モデル未読み込み"
        case let .loading(msg): return msg
        case let .ready(name): return "準備完了 (\(name))"
        case let .failed(err): return "エラー: \(err)"
        }
    }
}

final class WhisperEngine {
    var onStateChange: ((WhisperModelState) -> Void)?
    var onAudioLevel: ((Float) -> Void)?

    private(set) var state: WhisperModelState = .idle {
        didSet {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.onStateChange?(self.state)
            }
        }
    }

    private var whisperKit: WhisperKit?
    private var loadedModelName: String?
    private var loadTask: Task<Void, Never>?

    private let audioEngine = AVAudioEngine()
    private let sampleLock = NSLock()
    private var recordedSamples: [Float] = []
    private var isRecording = false

    private let targetFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )!

    static var isMicrophoneAuthorized: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    static func requestMicrophoneAccess(completion: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async {
                completion(granted)
            }
        }
    }

    func prepareModel(_ preset: WhisperModelPreset) {
        if loadedModelName == preset.rawValue, whisperKit != nil {
            state = .ready(preset.displayName)
            return
        }

        loadTask?.cancel()
        whisperKit = nil
        loadedModelName = nil
        state = .loading("モデルを準備中（初回はダウンロードされます）…")

        loadTask = Task { [weak self] in
            do {
                let config = WhisperKitConfig(
                    model: preset.rawValue,
                    verbose: false,
                    prewarm: true,
                    load: true,
                    download: true
                )
                let pipe = try await WhisperKit(config)
                guard !Task.isCancelled else { return }
                self?.whisperKit = pipe
                self?.loadedModelName = preset.rawValue
                self?.state = .ready(preset.displayName)
            } catch {
                guard !Task.isCancelled else { return }
                self?.state = .failed(error.localizedDescription)
            }
        }
    }

    func startRecording() -> String? {
        guard !isRecording else { return nil }

        guard Self.isMicrophoneAuthorized else {
            Self.requestMicrophoneAccess { _ in }
            return "マイクの権限を許可してください"
        }

        guard whisperKit != nil else {
            return "WhisperKit モデルを準備中です…少しお待ちください"
        }

        sampleLock.lock()
        recordedSamples.removeAll(keepingCapacity: true)
        sampleLock.unlock()

        let inputNode = audioEngine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        let inputSampleRate = inputFormat.sampleRate
        let channelCount = Int(inputFormat.channelCount)

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }
            self.appendResampledSamples(
                buffer: buffer,
                inputSampleRate: inputSampleRate,
                channelCount: channelCount
            )
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
            isRecording = true
            return nil
        } catch {
            inputNode.removeTap(onBus: 0)
            return "マイクの起動に失敗しました: \(error.localizedDescription)"
        }
    }

    func stopAndTranscribe(language: String = "ja", completion: @escaping (Result<String, Error>) -> Void) {
        guard isRecording else {
            completion(.success(""))
            return
        }
        isRecording = false

        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)

        sampleLock.lock()
        let samples = recordedSamples
        recordedSamples.removeAll(keepingCapacity: false)
        sampleLock.unlock()

        // Ignore ultra-short accidental taps (< 0.2s at 16kHz)
        guard samples.count > 3200, let pipe = whisperKit else {
            DispatchQueue.main.async {
                completion(.success(""))
            }
            return
        }

        Task {
            do {
                let options = DecodingOptions(
                    task: .transcribe,
                    language: language,
                    temperature: 0.0,
                    usePrefillPrompt: true,
                    usePrefillCache: true,
                    skipSpecialTokens: true,
                    withoutTimestamps: true
                )
                let results = try await pipe.transcribe(audioArray: samples, decodeOptions: options)
                let rawText = results
                    .map { $0.text }
                    .joined(separator: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let text = Self.cleanTranscript(rawText)

                DispatchQueue.main.async {
                    completion(.success(text))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }

    func cancelRecording() {
        guard isRecording else { return }
        isRecording = false
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        sampleLock.lock()
        recordedSamples.removeAll(keepingCapacity: false)
        sampleLock.unlock()
    }

    private func appendResampledSamples(
        buffer: AVAudioPCMBuffer,
        inputSampleRate: Double,
        channelCount: Int
    ) {
        guard let channelData = buffer.floatChannelData else { return }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0, channelCount > 0, inputSampleRate > 0 else { return }

        // Mix down to mono
        var mono = [Float](repeating: 0, count: frameCount)
        if channelCount == 1 {
            let ptr = channelData[0]
            for i in 0..<frameCount {
                mono[i] = ptr[i]
            }
        } else {
            let scale = 1.0 / Float(channelCount)
            for ch in 0..<channelCount {
                let ptr = channelData[ch]
                for i in 0..<frameCount {
                    mono[i] += ptr[i] * scale
                }
            }
        }

        // Compute RMS level with perceptual (sqrt) boost so normal speech visibly animates the waveform
        var sumSq: Float = 0
        for s in mono {
            sumSq += s * s
        }
        let rms = sqrt(sumSq / Float(frameCount))
        let boosted = min(max(sqrt(rms * 18.0), 0.0), 1.0)
        DispatchQueue.main.async { [weak self] in
            self?.onAudioLevel?(boosted)
        }

        // Linear resample to 16 kHz
        let targetRate = 16_000.0
        let resampled: [Float]
        if abs(inputSampleRate - targetRate) < 1.0 {
            resampled = mono
        } else {
            let step = inputSampleRate / targetRate
            let outCount = max(1, Int(Double(frameCount) / step))
            var out = [Float](repeating: 0, count: outCount)
            for i in 0..<outCount {
                let srcPos = Double(i) * step
                let idx = Int(srcPos)
                let frac = Float(srcPos - Double(idx))
                if idx + 1 < frameCount {
                    out[i] = mono[idx] * (1.0 - frac) + mono[idx + 1] * frac
                } else if idx < frameCount {
                    out[i] = mono[idx]
                }
            }
            resampled = out
        }

        sampleLock.lock()
        recordedSamples.append(contentsOf: resampled)
        sampleLock.unlock()
    }

    private static func cleanTranscript(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        // Filter out pure Whisper silence/noise hallucinations like "(音声)", "[音楽]", "(笑)"
        if (trimmed.hasPrefix("(") && trimmed.hasSuffix(")"))
            || (trimmed.hasPrefix("（") && trimmed.hasSuffix("）"))
            || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")) {
            return ""
        }
        return trimmed
    }
}

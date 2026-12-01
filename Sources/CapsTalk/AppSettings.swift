import Foundation

enum SpeechBackend: String, CaseIterable, Identifiable {
    case whisperKit = "whisperKit"
    case macOSDictation = "macOSDictation"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .whisperKit: return "WhisperKit（途切れない・高精度）"
        case .macOSDictation: return "macOS 標準音声入力"
        }
    }

    var shortName: String {
        switch self {
        case .whisperKit: return "WhisperKit"
        case .macOSDictation: return "macOS 標準"
        }
    }
}

enum WhisperModelPreset: String, CaseIterable, Identifiable {
    case base = "openai_whisper-base"
    case small = "openai_whisper-small"
    case largeV3Turbo = "openai_whisper-large-v3-v20240930_turbo"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .base: return "Base（軽量・約140MB）"
        case .small: return "Small（バランス・約460MB）"
        case .largeV3Turbo: return "Large v3 Turbo（最高精度・約600MB）"
        }
    }
}

enum TriggerKey: String, CaseIterable, Identifiable {
    case capsLock = "capsLock"
    case fn = "fn"
    case rightCommand = "rightCommand"
    case rightOption = "rightOption"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .capsLock: return "Caps Lock"
        case .fn: return "Fn (Globe)"
        case .rightCommand: return "右 Command (⌘)"
        case .rightOption: return "右 Option (⌥)"
        }
    }
}

enum InputMode: String, CaseIterable, Identifiable {
    case hold = "hold"
    case toggle = "toggle"
    case hybrid = "hybrid"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .hold: return "長押し"
        case .toggle: return "1回押し（トグル）"
        case .hybrid: return "両方（自動）"
        }
    }
}

enum AutoSendMode: String, CaseIterable, Identifiable {
    case enter = "enter"
    case cmdEnter = "cmdEnter"
    case inputOnly = "inputOnly"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .enter: return "自動送信 (Enter)"
        case .cmdEnter: return "自動送信 (⌘ + Enter)"
        case .inputOnly: return "送信しない（入力のみ）"
        }
    }
}

enum HUDPosition: String, CaseIterable, Identifiable {
    case bottom = "bottom"
    case top = "top"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .bottom: return "画面の下端"
        case .top: return "画面の上端"
        }
    }
}

enum HUDAccent: String, CaseIterable, Identifiable {
    case green = "green"
    case red = "red"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .green: return "緑（LED と統一）"
        case .red: return "赤（録音カラー）"
        }
    }
}

enum SendDelayPreset: Int, CaseIterable, Identifiable {
    case fast = 200
    case balanced = 350
    case safe = 550

    var id: Int { rawValue }

    var displayName: String {
        switch self {
        case .fast: return "速め (0.20秒)"
        case .balanced: return "標準 (0.35秒)"
        case .safe: return "確実 (0.55秒)"
        }
    }

    var seconds: Double {
        Double(rawValue) / 1000.0
    }
}

final class AppSettings {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let speechBackend = "capstalk.speechBackend"
        static let whisperModel = "capstalk.whisperModel"
        static let triggerKey = "capstalk.triggerKey"
        static let inputMode = "capstalk.inputMode"
        static let autoSendMode = "capstalk.autoSendMode"
        static let sendDelayMs = "capstalk.sendDelayMs"
        static let syncCapsLockLED = "capstalk.syncCapsLockLED"
        static let hudPosition = "capstalk.hudPosition"
        static let hudAccent = "capstalk.hudAccent"
    }

    var onChange: (() -> Void)?

    var hudPosition: HUDPosition {
        get {
            guard let raw = defaults.string(forKey: Keys.hudPosition),
                  let value = HUDPosition(rawValue: raw) else {
                return .bottom
            }
            return value
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.hudPosition)
            onChange?()
        }
    }

    var hudAccent: HUDAccent {
        get {
            guard let raw = defaults.string(forKey: Keys.hudAccent),
                  let value = HUDAccent(rawValue: raw) else {
                return .green
            }
            return value
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.hudAccent)
            onChange?()
        }
    }

    var speechBackend: SpeechBackend {
        get {
            guard let raw = defaults.string(forKey: Keys.speechBackend),
                  let value = SpeechBackend(rawValue: raw) else {
                return .whisperKit
            }
            return value
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.speechBackend)
            onChange?()
        }
    }

    var whisperModel: WhisperModelPreset {
        get {
            guard let raw = defaults.string(forKey: Keys.whisperModel),
                  let value = WhisperModelPreset(rawValue: raw) else {
                return .small
            }
            return value
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.whisperModel)
            onChange?()
        }
    }

    var inputMode: InputMode {
        get {
            guard let raw = defaults.string(forKey: Keys.inputMode),
                  let value = InputMode(rawValue: raw) else {
                return .hold
            }
            return value
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.inputMode)
            onChange?()
        }
    }

    var triggerKey: TriggerKey {
        get {
            guard let raw = defaults.string(forKey: Keys.triggerKey),
                  let value = TriggerKey(rawValue: raw) else {
                return .capsLock
            }
            return value
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.triggerKey)
            onChange?()
        }
    }

    var autoSendMode: AutoSendMode {
        get {
            guard let raw = defaults.string(forKey: Keys.autoSendMode),
                  let value = AutoSendMode(rawValue: raw) else {
                return .enter
            }
            return value
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.autoSendMode)
            onChange?()
        }
    }

    var sendDelay: SendDelayPreset {
        get {
            let raw = defaults.integer(forKey: Keys.sendDelayMs)
            return SendDelayPreset(rawValue: raw) ?? .balanced
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.sendDelayMs)
            onChange?()
        }
    }

    var syncCapsLockLED: Bool {
        get {
            if defaults.object(forKey: Keys.syncCapsLockLED) == nil {
                return true
            }
            return defaults.bool(forKey: Keys.syncCapsLockLED)
        }
        set {
            defaults.set(newValue, forKey: Keys.syncCapsLockLED)
            onChange?()
        }
    }
}

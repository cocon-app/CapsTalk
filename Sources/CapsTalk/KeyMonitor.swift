import AppKit
import Carbon
import Foundation
import IOKit
import IOKit.hid
import IOKit.hidsystem

final class KeyMonitor {
    var onTriggerDown: (() -> Void)?
    var onTriggerUp: (() -> Void)?
    var onCommitWithoutSend: (() -> Void)?
    var isRecordingProvider: (() -> Bool)?

    private(set) var isTriggerPressed = false
    private(set) var inputMonitoringGrantedAtLaunch = false

    private var hidManager: IOHIDManager?

    static var isInputMonitoringGranted: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    static func requestInputMonitoringAccess() {
        let status = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
        if status == kIOHIDAccessTypeUnknown {
            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    func start() {
        inputMonitoringGrantedAtLaunch = Self.isInputMonitoringGranted
        setupHIDManager()
    }

    func stop() {
        if let manager = hidManager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            hidManager = nil
        }
    }

    func resetTriggerState() {
        isTriggerPressed = false
    }

    func restartHIDManagerIfNeeded() {
        guard Self.isInputMonitoringGranted else { return }
        if hidManager == nil {
            setupHIDManager()
        }
    }

    // MARK: - Caps Lock LED / Modifier Lock Control

    func setCapsLockState(_ enabled: Bool) {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching(kIOHIDSystemClass)
        )
        if service != 0 {
            defer { IOObjectRelease(service) }
            var connect: io_connect_t = 0
            if IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS {
                defer { IOServiceClose(connect) }
                IOHIDSetModifierLockState(connect, Int32(kIOHIDCapsLockState), enabled)
            }
        }

        setPhysicalCapsLockLED(enabled)
    }

    private func setPhysicalCapsLockLED(_ enabled: Bool) {
        guard let manager = hidManager,
              let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else {
            return
        }

        let matchDict: [String: Any] = [
            kIOHIDElementUsagePageKey as String: kHIDPage_LEDs,
            kIOHIDElementUsageKey as String: kHIDUsage_LED_CapsLock
        ]

        for device in devices {
            guard let elements = IOHIDDeviceCopyMatchingElements(
                device,
                matchDict as CFDictionary,
                IOOptionBits(kIOHIDOptionsTypeNone)
            ) as? [IOHIDElement] else {
                continue
            }

            for element in elements {
                let value = IOHIDValueCreateWithIntegerValue(
                    kCFAllocatorDefault,
                    element,
                    0,
                    enabled ? 1 : 0
                )
                IOHIDDeviceSetValue(device, element, value)
            }
        }
    }

    func forceTurnOnCapsLockLED(isStillRecording: @escaping () -> Bool) {
        setCapsLockState(true)
        for delay in [0.06, 0.16, 0.30] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, isStillRecording() else { return }
                self.setCapsLockState(true)
            }
        }
    }

    func forceTurnOffCapsLockLED(isStillRecording: @escaping () -> Bool) {
        setCapsLockState(false)
        for delay in [0.06, 0.16, 0.30] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, !isStillRecording() else { return }
                self.setCapsLockState(false)
            }
        }
    }

    // MARK: - HID Manager (Physical Caps Lock Down/Up & Shift)

    private func setupHIDManager() {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

        let keyboardMatch: [String: Any] = [
            kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Keyboard
        ]
        let keypadMatch: [String: Any] = [
            kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Keypad
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, [keyboardMatch, keypadMatch] as CFArray)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(
            manager,
            { context, _, _, value in
                guard let context else { return }
                let monitor = Unmanaged<KeyMonitor>.fromOpaque(context).takeUnretainedValue()
                monitor.handleHIDValue(value)
            },
            context
        )

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        hidManager = manager
    }

    private func handleHIDValue(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let usagePage = IOHIDElementGetUsagePage(element)
        let usage = IOHIDElementGetUsage(element)
        let pressed = IOHIDValueGetIntegerValue(value) != 0

        guard usagePage == UInt32(kHIDPage_KeyboardOrKeypad) else { return }

        if (usage == UInt32(kHIDUsage_KeyboardLeftShift) || usage == UInt32(kHIDUsage_KeyboardRightShift)),
           pressed,
           (isRecordingProvider?() ?? false) {
            isTriggerPressed = false
            DispatchQueue.main.async { [weak self] in
                self?.onCommitWithoutSend?()
            }
            return
        }

        if usage == UInt32(kHIDUsage_KeyboardCapsLock) {
            handleTriggerTransition(pressed: pressed)
        }
    }

    private func handleTriggerTransition(pressed: Bool) {
        if pressed && !isTriggerPressed {
            isTriggerPressed = true
            DispatchQueue.main.async { [weak self] in
                self?.onTriggerDown?()
            }
        } else if !pressed && isTriggerPressed {
            isTriggerPressed = false
            DispatchQueue.main.async { [weak self] in
                self?.onTriggerUp?()
            }
        }
    }
}

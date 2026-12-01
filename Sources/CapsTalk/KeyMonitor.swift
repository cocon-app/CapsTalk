import AppKit
import Carbon
import Foundation
import IOKit
import IOKit.hid
import IOKit.hidsystem

final class KeyMonitor {
    var onTriggerDown: (() -> Void)?
    var onTriggerUp: (() -> Void)?
    var onCancel: (() -> Void)?
    var onCommitWithoutSend: (() -> Void)?
    var isRecordingProvider: (() -> Bool)?

    private(set) var isTriggerPressed = false
    private(set) var inputMonitoringGranted = false
    var ignoreSyntheticEvents = false

    private var hidManager: IOHIDManager?
    private var eventTap: CFMachPort?
    private var eventTapSource: CFRunLoopSource?
    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var globalKeyDownMonitor: Any?
    private var localKeyDownMonitor: Any?

    func start() {
        setupHIDManager()
        setupEventMonitors()
    }

    func stop() {
        if let manager = hidManager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            hidManager = nil
        }

        if let source = eventTapSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            eventTapSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            eventTap = nil
        }

        if let m = globalFlagsMonitor { NSEvent.removeMonitor(m); globalFlagsMonitor = nil }
        if let m = localFlagsMonitor { NSEvent.removeMonitor(m); localFlagsMonitor = nil }
        if let m = globalKeyDownMonitor { NSEvent.removeMonitor(m); globalKeyDownMonitor = nil }
        if let m = localKeyDownMonitor { NSEvent.removeMonitor(m); localKeyDownMonitor = nil }
    }

    func resetTriggerState() {
        isTriggerPressed = false
    }

    func retryHIDOpenIfNeeded() {
        if !inputMonitoringGranted, let manager = hidManager {
            let status = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            if status == kIOReturnSuccess {
                inputMonitoringGranted = true
            }
        }
    }

    // MARK: - Caps Lock LED / Modifier Lock Control

    func setCapsLockState(_ enabled: Bool) {
        // 1. Update HID modifier lock state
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

        // 2. Directly drive the physical Caps Lock LED element on connected HID keyboards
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

    // MARK: - Event Tap (Swallow Escape only while recording so text focus stays in place)

    private func setupEscapeSwallowTap() {
        guard eventTap == nil, DictationController.isAccessibilityTrusted else { return }

        let mask = CGEventMask((1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue))
        let context = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<KeyMonitor>.fromOpaque(userInfo).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = monitor.eventTap {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                    return Unmanaged.passUnretained(event)
                }

                // Swallow Escape (keyCode 53) only while recording so the focused input box does not blur
                let recording = monitor.isTriggerPressed || (monitor.isRecordingProvider?() ?? false)
                if recording, event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Escape) {
                    if type == .keyDown {
                        monitor.isTriggerPressed = false
                        DispatchQueue.main.async {
                            monitor.onCancel?()
                        }
                    }
                    return nil
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: context
        ) else {
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        eventTapSource = source
    }

    // MARK: - HID Manager (Physical Caps Lock Down/Up)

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
        let status = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        inputMonitoringGranted = (status == kIOReturnSuccess)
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

        guard AppSettings.shared.triggerKey == .capsLock else { return }

        if usage == UInt32(kHIDUsage_KeyboardCapsLock) {
            handleTriggerTransition(pressed: pressed)
        }
    }

    // MARK: - NSEvent Monitors (Fn / Right Command / Right Option / Esc)

    private func setupEventMonitors() {
        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlagsChanged(event)
        }
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlagsChanged(event)
            return event
        }
        globalKeyDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKeyDown(event)
        }
        localKeyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKeyDown(event)
            return event
        }
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        guard !ignoreSyntheticEvents else { return }

        // Single Shift press while recording -> stop, turn off LED, and paste without sending
        if (event.keyCode == 56 || event.keyCode == 60),
           event.modifierFlags.contains(.shift),
           (isRecordingProvider?() ?? false) {
            isTriggerPressed = false
            DispatchQueue.main.async { [weak self] in
                self?.onCommitWithoutSend?()
            }
            return
        }

        let trigger = AppSettings.shared.triggerKey
        switch trigger {
        case .capsLock:
            break
        case .fn:
            let pressed = event.modifierFlags.contains(.function)
            handleTriggerTransition(pressed: pressed)
        case .rightCommand:
            if event.keyCode == 54 {
                let pressed = event.modifierFlags.contains(.command)
                handleTriggerTransition(pressed: pressed)
            }
        case .rightOption:
            if event.keyCode == 61 {
                let pressed = event.modifierFlags.contains(.option)
                handleTriggerTransition(pressed: pressed)
            }
        }
    }

    private func handleKeyDown(_ event: NSEvent) {
        // Escape cancel intentionally disabled to keep text field focus intact.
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

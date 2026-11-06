// Two fixed global shortcuts, registered only while the input method is running.
import AppKit
import Carbon

final class InputSourceShortcuts {
    struct Binding {
        let id: UInt32
        let keyCode: UInt32
        let sourceID: String
        let title: String
    }

    static let shared = InputSourceShortcuts()
    static let statusEnvironmentKey = "ARRAY30_SHORTCUT_STATUS"
    private static var isPreferencesProcess: Bool {
        CommandLine.arguments.dropFirst().first == "--array30-preferences"
    }
    static let signature: OSType = 0x41333053 // A30S
    static let modifiers = UInt32(shiftKey | optionKey)
    static let bindings = [
        Binding(id: 1, keyCode: UInt32(kVK_ANSI_1),
                sourceID: "local.array30.inputmethod.RustTrial", title: "Array30"),
        Binding(id: 2, keyCode: UInt32(kVK_ANSI_2),
                sourceID: "org.openvanilla.inputmethod.McBopomofo.McBopomofo.Bopomofo", title: "McBopomofo"),
    ]

    private let registrationModifiers: UInt32
    private var handler: EventHandlerRef?
    private var registrations: [UInt32: EventHotKeyRef] = [:]
    private var pressed = Set<UInt32>()
    private(set) var registrationStatus: [UInt32: OSStatus] = [:]
    private let selectSource: (String) -> OSStatus
    private let reportFailure: (String, OSStatus) -> Void

    init(modifiers: UInt32 = InputSourceShortcuts.modifiers,
         selectSource: @escaping (String) -> OSStatus = InputSourceShortcuts.selectEnabledSource,
         reportFailure: @escaping (String, OSStatus) -> Void = { identifier, status in
             NSLog("Array30 input source shortcut failed: %@ (%d)", identifier, status)
             NSSound.beep()
         }) {
        self.registrationModifiers = modifiers
        self.selectSource = selectSource
        self.reportFailure = reportFailure
    }

    deinit { stop() }

    func start() {
        precondition(Thread.isMainThread)
        guard !Self.isPreferencesProcess else { return }
        if handler == nil {
            var types = [
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
            ]
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<InputSourceShortcuts>.fromOpaque(userData).takeUnretainedValue()
                return owner.handle(event)
            }, types.count, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard result == noErr else {
                for binding in Self.bindings { registrationStatus[binding.id] = result }
                return
            }
        }
        for binding in Self.bindings where registrations[binding.id] == nil {
            var reference: EventHotKeyRef?
            let result = RegisterEventHotKey(binding.keyCode, registrationModifiers,
                EventHotKeyID(signature: Self.signature, id: binding.id), GetApplicationEventTarget(),
                OptionBits(kEventHotKeyExclusive), &reference)
            registrationStatus[binding.id] = result
            if result == noErr, let reference { registrations[binding.id] = reference }
            if result != noErr {
                NSLog("Array30 shortcut %u could not register (%d)", binding.id, result)
            }
        }
    }

    func stop() {
        precondition(Thread.isMainThread)
        for reference in registrations.values { UnregisterEventHotKey(reference) }
        registrations.removeAll()
        pressed.removeAll()
        registrationStatus.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }

    private func handle(_ event: EventRef) -> OSStatus {
        guard GetEventClass(event) == OSType(kEventClassKeyboard) else {
            return OSStatus(eventNotHandledErr)
        }
        var identifier = EventHotKeyID()
        let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
        guard status == noErr, identifier.signature == Self.signature,
              registrations[identifier.id] != nil,
              let binding = Self.bindings.first(where: { $0.id == identifier.id }) else {
            return OSStatus(eventNotHandledErr)
        }
        switch GetEventKind(event) {
        case UInt32(kEventHotKeyPressed):
            pressed.insert(identifier.id)
        case UInt32(kEventHotKeyReleased):
            // Release fires once and avoids interpreting held digits in the new IME.
            guard pressed.remove(identifier.id) != nil else { return noErr }
            let result = selectSource(binding.sourceID)
            if result != noErr { reportFailure(binding.sourceID, result) }
        default:
            return OSStatus(eventNotHandledErr)
        }
        return noErr
    }

    static func enabledSource(_ identifier: String) -> TISInputSource? {
        let filter = [kTISPropertyInputSourceID as String: identifier] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] else {
            return nil
        }
        return list.first { source in
            for key in [kTISPropertyInputSourceIsEnabled, kTISPropertyInputSourceIsSelectCapable] {
                guard let pointer = TISGetInputSourceProperty(source, key),
                      Unmanaged<CFBoolean>.fromOpaque(pointer).takeUnretainedValue() == kCFBooleanTrue else {
                    return false
                }
            }
            return true
        }
    }

    static func selectEnabledSource(_ identifier: String) -> OSStatus {
        guard let source = enabledSource(identifier) else { return OSStatus(paramErr) }
        // Never register, enable, disable or remove input sources as a side effect.
        return TISSelectInputSource(source)
    }

    var statusDescription: String {
        // The short-lived settings process must not register the parent's keys.
        // Each opening receives a fresh status snapshot from the input server.
        if Self.isPreferencesProcess {
            return ProcessInfo.processInfo.environment[Self.statusEnvironmentKey]
                ?? NSLocalizedString("Open preferences from the input source menu to see shortcut status.", comment: "")
        }
        let lines = Self.bindings.map { binding -> String in
            let state: String
            if registrationStatus[binding.id] != noErr {
                state = NSLocalizedString("Unavailable (shortcut registration failed)", comment: "")
            } else if Self.enabledSource(binding.sourceID) == nil {
                state = NSLocalizedString("Add this input source in Keyboard settings", comment: "")
            } else {
                state = NSLocalizedString("Ready", comment: "")
            }
            return "Shift＋Option＋\(binding.id)　\(NSLocalizedString(binding.title, comment: ""))\n\(state)"
        }
        return lines.joined(separator: "\n\n")
    }
}

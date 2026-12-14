import Carbon
import Foundation

public final class HotkeyService {
    public static let shared = HotkeyService()

    private var eventHandlerRef: EventHandlerRef?
    private var registeredRefs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]

    private init() {
        installHandlerIfNeeded()
    }

    public func registerAll(
        toggleNotchEnabled: Bool,
        toggleNotchBinding: ShortcutBinding,
        onToggleNotch: @escaping () -> Void,
        dictationEnabled: Bool,
        dictationBinding: ShortcutBinding,
        onDictation: @escaping () -> Void,
        screenshotEnabled: Bool,
        screenshotBinding: ShortcutBinding,
        onScreenshot: @escaping () -> Void
    ) {
        unregisterAll()
        if dictationEnabled {
            register(id: 1, binding: dictationBinding, action: onDictation)
        }
        if screenshotEnabled {
            register(id: 2, binding: screenshotBinding, action: onScreenshot)
        }
        if toggleNotchEnabled {
            register(id: 3, binding: toggleNotchBinding, action: onToggleNotch)
        }
    }

    public func unregisterAll() {
        for (_, ref) in registeredRefs {
            UnregisterEventHotKey(ref)
        }
        registeredRefs.removeAll()
        handlers.removeAll()
    }

    private func register(id: UInt32, binding: ShortcutBinding, action: @escaping () -> Void) {
        var hotKeyRef: EventHotKeyRef?
        let signature = OSType(0x48594452) // "HYDR"
        let hotKeyID = EventHotKeyID(signature: signature, id: id)
        let status = RegisterEventHotKey(
            binding.keyCode,
            binding.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status == noErr, let ref = hotKeyRef {
            registeredRefs[id] = ref
            handlers[id] = action
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event = event, let userData = userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            let err = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            if err == noErr {
                let svc = Unmanaged<HotkeyService>.fromOpaque(userData).takeUnretainedValue()
                let action = svc.handlers[hotKeyID.id]
                DispatchQueue.main.async {
                    action?()
                }
            }
            return noErr
        }
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventSpec, selfPtr, &eventHandlerRef)
    }
}

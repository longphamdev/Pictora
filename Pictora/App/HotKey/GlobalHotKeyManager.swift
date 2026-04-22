import AppKit
import Carbon
import Foundation

@MainActor
final class GlobalHotKeyManager {
    private let signature = OSType(0x50494354)
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var eventHandler: EventHandlerRef?
    private let onTrigger: @MainActor (UInt32) -> Void

    init(onTrigger: @escaping @MainActor (UInt32) -> Void) {
        self.onTrigger = onTrigger
        installHandlerIfNeeded()
    }

    func updateShortcuts(_ shortcuts: [UInt32: KeyboardShortcut]) {
        unregisterAllHotKeys()

        for (id, shortcut) in shortcuts {
            var hotKeyID = EventHotKeyID(signature: signature, id: id)
            var hotKeyRef: EventHotKeyRef?
            RegisterEventHotKey(
                UInt32(shortcut.keyCode),
                shortcut.carbonModifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKeyRef
            )
            if let hotKeyRef {
                hotKeyRefs[id] = hotKeyRef
            }
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData else { return noErr }
            let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()

            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )

            if status == noErr, hotKeyID.signature == manager.signature {
                Task { @MainActor in manager.onTrigger(hotKeyID.id) }
            }
            return noErr
        }, 1, &eventType, UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque()), &eventHandler)
    }

    private func unregisterAllHotKeys() {
        for (_, hotKeyRef) in hotKeyRefs {
            UnregisterEventHotKey(hotKeyRef)
        }
        hotKeyRefs.removeAll()
    }
}

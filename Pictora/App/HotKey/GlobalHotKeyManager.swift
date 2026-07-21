import AppKit
import Carbon
import Foundation

enum GlobalHotKeyRegistrationError: LocalizedError, Equatable {
    case duplicate(KeyboardShortcut)
    case registrationFailed(id: UInt32, status: OSStatus)
    indirect case rollbackFailed(
        original: GlobalHotKeyRegistrationError,
        rollback: GlobalHotKeyRegistrationError
    )

    var errorDescription: String? {
        switch self {
        case .duplicate(let shortcut):
            return "The shortcut \(shortcut.displayString) is already assigned."
        case .registrationFailed(_, let status):
            return "macOS could not register the shortcut (Carbon error \(status))."
        case .rollbackFailed(let original, let rollback):
            return "Shortcut registration failed (\(original.localizedDescription)), and the previous shortcuts could not be restored (\(rollback.localizedDescription))."
        }
    }
}

@MainActor
final class GlobalHotKeyManager {
    private let signature = OSType(0x50494354)
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var registeredShortcuts: [UInt32: KeyboardShortcut] = [:]
    private var eventHandler: EventHandlerRef?
    private let onTrigger: @MainActor (UInt32) -> Void

    init(onTrigger: @escaping @MainActor (UInt32) -> Void) {
        self.onTrigger = onTrigger
        installHandlerIfNeeded()
    }

    static func validateNoDuplicateShortcuts(_ shortcuts: [UInt32: KeyboardShortcut]) throws {
        if let duplicate = Dictionary(grouping: shortcuts.values, by: { $0 }).first(where: { $0.value.count > 1 })?.key {
            throw GlobalHotKeyRegistrationError.duplicate(duplicate)
        }
    }

    func updateShortcuts(_ shortcuts: [UInt32: KeyboardShortcut]) throws {
        try Self.validateNoDuplicateShortcuts(shortcuts)

        let previousShortcuts = registeredShortcuts
        unregisterAllHotKeys()

        do {
            try register(shortcuts)
            registeredShortcuts = shortcuts
        } catch let registrationError as GlobalHotKeyRegistrationError {
            unregisterAllHotKeys()
            do {
                try register(previousShortcuts)
                registeredShortcuts = previousShortcuts
            } catch let rollbackError as GlobalHotKeyRegistrationError {
                unregisterAllHotKeys()
                registeredShortcuts.removeAll()
                throw GlobalHotKeyRegistrationError.rollbackFailed(
                    original: registrationError,
                    rollback: rollbackError
                )
            }
            throw registrationError
        }
    }

    private func register(_ shortcuts: [UInt32: KeyboardShortcut]) throws {
        for (id, shortcut) in shortcuts.sorted(by: { $0.key < $1.key }) {
            let hotKeyID = EventHotKeyID(signature: signature, id: id)
            var hotKeyRef: EventHotKeyRef?
            let status = RegisterEventHotKey(
                UInt32(shortcut.keyCode),
                shortcut.carbonModifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKeyRef
            )
            guard status == noErr, let hotKeyRef else {
                throw GlobalHotKeyRegistrationError.registrationFailed(id: id, status: status)
            }
            hotKeyRefs[id] = hotKeyRef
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

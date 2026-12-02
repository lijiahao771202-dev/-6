import Carbon
import Foundation

/// 全局快捷键管理器：
/// - ⌥ + ⇧ + = : 当前聚焦目标推进
/// - ⌥ + ⇧ + 1 / 2 / 3 : 直接给第 1 / 2 / 3 个目标推进（盲操神器）
final class GlobalHotkeyManager {
    static let shared = GlobalHotkeyManager()

    private var hotKeyRefs: [EventHotKeyRef] = []
    private var eventHandlerRef: EventHandlerRef?
    private var onTriggerActive: (() -> Void)?
    private var onTriggerIndex: ((Int) -> Void)?

    private init() {}

    func registerHotKeys(
        onActive: @escaping () -> Void,
        onIndex: @escaping (Int) -> Void
    ) {
        self.onTriggerActive = onActive
        self.onTriggerIndex = onIndex
        unregister()

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, userData -> OSStatus in
                guard let userData, let eventRef else { return noErr }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                if status == noErr {
                    let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                    DispatchQueue.main.async {
                        switch hotKeyID.id {
                        case 1: manager.onTriggerActive?()
                        case 2: manager.onTriggerIndex?(0)
                        case 3: manager.onTriggerIndex?(1)
                        case 4: manager.onTriggerIndex?(2)
                        default: break
                        }
                    }
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )

        let modifiers = UInt32(optionKey | shiftKey)
        let mappings: [(UInt32, Int)] = [
            (1, kVK_ANSI_Equal), // ⌥⇧=
            (2, kVK_ANSI_1),     // ⌥⇧1
            (3, kVK_ANSI_2),     // ⌥⇧2
            (4, kVK_ANSI_3)      // ⌥⇧3
        ]

        for (id, keyCode) in mappings {
            let hotKeyID = EventHotKeyID(signature: OSType(0x4D474C53), id: id)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                UInt32(keyCode),
                modifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                hotKeyRefs.append(ref)
            }
        }
    }

    func unregister() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    deinit {
        unregister()
    }
}

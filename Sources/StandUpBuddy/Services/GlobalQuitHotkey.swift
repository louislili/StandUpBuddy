import AppKit
import Carbon.HIToolbox

/// 原生 Carbon 全局热键：Control + Q 立即退出「站起来」。
/// 只在 App 运行时注册、退出即自动注销，不需要辅助功能权限，也不抢占 Cmd+Q（别的软件照常退出）。
final class GlobalQuitHotkey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    var onTrigger: (() -> Void)?

    func register() {
        guard hotKeyRef == nil else { return }
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, _, userData -> OSStatus in
            guard let userData else { return OSStatus(eventNotHandledErr) }
            let me = Unmanaged<GlobalQuitHotkey>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { me.onTrigger?() }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &spec, selfPtr, &handlerRef)
        let hotKeyID = EventHotKeyID(signature: OSType(0x53554B51), id: 1) // 'SUKQ'
        RegisterEventHotKey(UInt32(kVK_ANSI_Q), UInt32(controlKey), hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let handler = handlerRef {
            RemoveEventHandler(handler)
            handlerRef = nil
        }
    }

    deinit { unregister() }
}

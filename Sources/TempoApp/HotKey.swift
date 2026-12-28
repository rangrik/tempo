import Carbon.HIToolbox

/// One key combination that works whatever app is in front. macOS asks no permission for it.
final class HotKey {
    private var key: EventHotKeyRef?
    private let press: () -> Void

    /// Every program that asks for the same keys hears them, and none is told. So pick keys nothing else uses.
    init?(key code: Int, modifiers: Int, press: @escaping () -> Void) {
        self.press = press
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, me in
            guard let me else { return noErr }
            // Carbon calls on the main thread.
            MainActor.assumeIsolated { Unmanaged<HotKey>.fromOpaque(me).takeUnretainedValue().press() }
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), nil)
        let name = EventHotKeyID(signature: OSType(0x54_4D_50_4F), id: 1)
        guard RegisterEventHotKey(UInt32(code), UInt32(modifiers), name, GetApplicationEventTarget(), 0, &key) == noErr else { return nil }
    }
}

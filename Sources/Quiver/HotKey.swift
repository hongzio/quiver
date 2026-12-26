import Carbon

/// 전역 단축키. Carbon 의 RegisterEventHotKey 는 손쉬운 사용 권한 없이도 쓸 수 있다.
/// 이벤트 처리기는 앱에 하나만 두고, 눌린 단축키의 ID 로 해당 HotKey 를 찾는다
final class HotKey {
    var onPress: (() -> Void)?
    /// 다른 앱이 이미 잡고 있는 등의 이유로 등록하지 못했으면 false
    private(set) var isRegistered = false
    private var hotKey: EventHotKeyRef?
    private let id: UInt32
    private let keyCode: Int
    private let modifiers: Int

    private static var nextID: UInt32 = 1
    private static var live: [UInt32: Weak] = [:]
    private static var handler: EventHandlerRef?
    private static let signature = OSType(0x5156_5248) // 'QVHR'

    private struct Weak { weak var hotKey: HotKey? }

    init(keyCode: Int, modifiers: Int) {
        id = Self.nextID
        Self.nextID += 1
        self.keyCode = keyCode
        self.modifiers = modifiers
        Self.installHandler()
        Self.live[id] = Weak(hotKey: self)
        if !Self.isSuspended { register() }
    }

    deinit {
        unregister()
        Self.live[id] = nil
    }

    /// 단축키를 새로 입력받는 동안에는 모두 풀어 둔다. 등록된 키는 앱에 키 입력으로 오지 않는다
    static var isSuspended = false {
        didSet {
            guard isSuspended != oldValue else { return }
            for hotKey in live.values.compactMap(\.hotKey) {
                isSuspended ? hotKey.unregister() : hotKey.register()
            }
        }
    }

    private func register() {
        guard hotKey == nil else { return }
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hotKeyID, GetApplicationEventTarget(), 0, &hotKey)
        isRegistered = status == noErr
        if !isRegistered { NSLog("Quiver: 단축키 등록 실패: \(status)") }
    }

    private func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }

    private static func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var pressed = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            guard status == noErr, pressed.signature == HotKey.signature,
                  let hotKey = HotKey.live[pressed.id]?.hotKey else { return OSStatus(eventNotHandledErr) }
            hotKey.onPress?()
            return noErr
        }, 1, &spec, nil, &handler)
    }
}

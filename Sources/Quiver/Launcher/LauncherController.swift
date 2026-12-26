import AppKit
import Carbon
import QuiverCore

/// 앱마다 정한 전역 단축키로 앱을 열거나 앞으로 가져온다
@MainActor
final class LauncherController: ObservableObject {
    @Published private(set) var shortcuts = AppShortcuts()
    /// 지금 단축키를 입력받는 앱
    @Published private(set) var recording: String?
    /// 다른 앱이 이미 쓰고 있어 등록하지 못한 앱
    @Published private(set) var failed: Set<String> = []
    @Published var message: String?

    /// Quiver 의 다른 기능이 쓰는 단축키
    static let reserved = [KeyCombo(keyCode: kVK_ANSI_V, modifiers: cmdKey | shiftKey): "클립보드 기록"]

    private static let key = "appShortcuts"
    private static let seededKey = "appShortcutsSeeded"
    private var hotKeys: [String: HotKey] = [:]
    private var keyMonitor: Any?

    func start() {
        if let data = UserDefaults.standard.data(forKey: Self.key), let saved = try? AppShortcuts.decode(data) {
            shortcuts = saved
        }
        // 기본 단축키는 처음 한 번만 넣는다. 나중에 지운 것이 다시 생기지 않게 한다
        if !UserDefaults.standard.bool(forKey: Self.seededKey) {
            shortcuts.addDefaults { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
            save()
            UserDefaults.standard.set(true, forKey: Self.seededKey)
        }
        registerAll()
    }

    func shutdown() {
        stopRecording()
        hotKeys = [:]
    }

    // MARK: 목록

    /// /Applications 에서 앱을 골라 목록에 넣고 바로 단축키를 입력받는다
    func addApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.message = "단축키로 열 앱을 고르세요"
        panel.prompt = "추가"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        let ids = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        ids.forEach { shortcuts.add($0) }
        save()
        if ids.count == 1, let id = ids.first, shortcuts.items.first(where: { $0.bundleID == id })?.combo == nil {
            startRecording(id)
        }
    }

    func remove(_ bundleID: String) {
        if recording == bundleID { stopRecording() }
        shortcuts.remove(bundleID)
        save()
        registerAll()
    }

    // MARK: 단축키 입력

    /// 다음에 누르는 키 조합을 이 앱의 단축키로 쓴다. ⎋ 는 취소, ⌫ 는 지우기
    func startRecording(_ bundleID: String) {
        stopRecording()
        message = nil
        recording = bundleID
        // 이미 등록된 단축키도 입력받을 수 있게 잠시 모두 푼다
        HotKey.isSuspended = true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // 로컬 모니터는 메인 스레드에서 불린다
            let keyCode = Int(event.keyCode)
            let modifiers = Self.carbonModifiers(event.modifierFlags)
            MainActor.assumeIsolated { self?.record(keyCode: keyCode, modifiers: modifiers) }
            return nil
        }
    }

    func stopRecording() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        guard recording != nil else { return }
        recording = nil
        HotKey.isSuspended = false
        registerAll()
    }

    private func record(keyCode: Int, modifiers: Int) {
        guard let id = recording else { return }
        if modifiers == 0 && keyCode == kVK_Escape {
            stopRecording()
            return
        }
        if modifiers == 0 && (keyCode == kVK_Delete || keyCode == kVK_ForwardDelete) {
            shortcuts.clear(id)
            save()
            stopRecording()
            return
        }
        switch shortcuts.assign(KeyCombo(keyCode: keyCode, modifiers: modifiers), to: id, reserved: Self.reserved) {
        case .assigned:
            save()
            stopRecording()
        case .needsModifier:
            // 계속 입력받는다
            message = "⌘ ⌥ ⌃ 중 하나와 함께 눌러 주세요"
        case .taken(let other):
            message = "\(Self.reserved.values.contains(other) ? other : MenuBarController.name(of: other)) 에서 쓰는 단축키예요"
        }
    }

    private static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> Int {
        var modifiers = 0
        if flags.contains(.command) { modifiers |= cmdKey }
        if flags.contains(.option) { modifiers |= optionKey }
        if flags.contains(.control) { modifiers |= controlKey }
        if flags.contains(.shift) { modifiers |= shiftKey }
        return modifiers
    }

    // MARK: 등록과 실행

    private func registerAll() {
        guard recording == nil else { return }
        hotKeys = [:]
        var failed: Set<String> = []
        for item in shortcuts.items {
            guard let combo = item.combo else { continue }
            let hotKey = HotKey(keyCode: combo.keyCode, modifiers: combo.modifiers)
            let id = item.bundleID
            hotKey.onPress = { [weak self] in
                MainActor.assumeIsolated { self?.launch(id) }
            }
            if !hotKey.isRegistered { failed.insert(id) }
            hotKeys[id] = hotKey
        }
        self.failed = failed
    }

    private func save() {
        if let data = try? shortcuts.encoded() { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    /// 꺼져 있으면 켜고, 켜져 있으면 앞으로 가져오고, 이미 맨 앞이면 숨긴다
    func launch(_ bundleID: String) {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID
        switch LaunchAction.decide(isFrontmost: front) {
        case .hide:
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).forEach { $0.hide() }
        case .open:
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                NSSound.beep()
                return
            }
            // 이미 켜진 앱도 Dock 아이콘을 누른 것처럼 앞으로 오고, 창이 없으면 새로 연다
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        }
    }
}

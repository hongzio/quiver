import AppKit
import Carbon
import QuiverCore

/// 전역 단축키를 관리한다: 앱마다 정한 단축키로 앱을 열거나 앞으로 가져오고, 창 관리 단축키로 창을 옮기고,
/// 런처 단축키로 앱 검색 창을 연다
@MainActor
final class LauncherController: ObservableObject {
    /// 단축키를 입력받는 대상
    enum Target: Hashable {
        case app(String)
        case window(WindowAction)
        case search
    }

    @Published private(set) var shortcuts = AppShortcuts()
    @Published private(set) var windowShortcuts = WindowShortcuts()
    /// 앱 검색 창을 여는 단축키. 지웠으면 nil
    @Published private(set) var searchShortcut: KeyCombo? = AppSearch.defaultCombo
    /// 런처 단축키를 누르면 부른다
    var onSearch: (() -> Void)?
    /// 지금 단축키를 입력받는 대상
    @Published private(set) var recording: Target?
    /// 다른 앱이 이미 쓰고 있어 등록하지 못한 대상
    @Published private(set) var failed: Set<Target> = []
    @Published var message: String?

    /// Quiver 의 다른 기능이 쓰는 단축키
    static let reserved = [KeyCombo(keyCode: kVK_ANSI_V, modifiers: cmdKey | shiftKey): "클립보드 기록"]

    private static let key = "appShortcuts"
    private static let seededKey = "appShortcutsSeeded"
    private static let windowKey = "windowShortcuts"
    private static let searchKey = "searchShortcut"
    private let windows = WindowManager()
    private var hotKeys: [Target: HotKey] = [:]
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
        if let data = UserDefaults.standard.data(forKey: Self.windowKey), let saved = try? WindowShortcuts.decode(data) {
            windowShortcuts = saved
        }
        // 지운 상태는 빈 배열로 저장한다. 저장한 적이 없으면 기본값을 쓰되, 이미 쓰는 키면 비워 둔다
        if let data = UserDefaults.standard.data(forKey: Self.searchKey), let saved = try? JSONDecoder().decode([KeyCombo].self, from: data) {
            searchShortcut = saved.first
        } else if let combo = searchShortcut, combos(except: .search)[combo] != nil {
            searchShortcut = nil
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
            startRecording(.app(id))
        }
    }

    func remove(_ bundleID: String) {
        if recording == .app(bundleID) { stopRecording() }
        shortcuts.remove(bundleID)
        save()
        registerAll()
    }

    // MARK: 단축키 입력

    /// 창 관리 단축키를 처음 값으로 되돌린다. 다른 기능과 겹치는 키는 비워 둔다
    func resetWindowShortcuts() {
        stopRecording()
        windowShortcuts.reset()
        let taken = combos(except: .window(.maximize))
        for action in WindowAction.allCases where windowShortcuts.combo(for: action).map({ taken[$0] != nil }) == true {
            windowShortcuts.clear(action)
        }
        save()
        registerAll()
    }

    /// 런처 단축키를 ⌥Space 로 되돌린다. 다른 기능이 쓰고 있으면 알려 준다
    func resetSearchShortcut() {
        stopRecording()
        let combo = AppSearch.defaultCombo
        if let other = combos(except: .search)[combo] {
            message = "\(other) 에서 쓰는 단축키예요"
            return
        }
        message = nil
        searchShortcut = combo
        save()
        registerAll()
    }

    /// 다음에 누르는 키 조합을 이 대상의 단축키로 쓴다. ⎋ 는 취소, ⌫ 는 지우기
    func startRecording(_ target: Target) {
        stopRecording()
        message = nil
        recording = target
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
        guard let target = recording else { return }
        if modifiers == 0 && keyCode == kVK_Escape {
            stopRecording()
            return
        }
        if modifiers == 0 && (keyCode == kVK_Delete || keyCode == kVK_ForwardDelete) {
            switch target {
            case .app(let id): shortcuts.clear(id)
            case .window(let action): windowShortcuts.clear(action)
            case .search: searchShortcut = nil
            }
            save()
            stopRecording()
            return
        }
        let combo = KeyCombo(keyCode: keyCode, modifiers: modifiers)
        let reserved = combos(except: target)
        let result: AppShortcuts.Assignment
        switch target {
        case .app(let id):
            result = shortcuts.assign(combo, to: id, reserved: reserved)
            // 앱끼리 겹치면 번들 ID 가 오므로 앱 이름으로 바꾼다
            if case .taken(let other) = result, !reserved.values.contains(other) {
                message = "\(MenuBarController.name(of: other)) 에서 쓰는 단축키예요"
                return
            }
        case .window(let action):
            result = windowShortcuts.assign(combo, to: action, reserved: reserved)
        case .search:
            if !combo.hasModifier {
                result = .needsModifier
            } else if let other = reserved[combo] {
                result = .taken(by: other)
            } else {
                searchShortcut = combo
                result = .assigned
            }
        }
        switch result {
        case .assigned:
            save()
            stopRecording()
        case .needsModifier:
            // 계속 입력받는다
            message = "⌘ ⌥ ⌃ 중 하나와 함께 눌러 주세요"
        case .taken(let other):
            message = "\(other) 에서 쓰는 단축키예요"
        }
    }

    /// target 이 속한 목록 바깥에서 쓰는 단축키와 그 이름. 같은 목록 안의 충돌은 목록이 직접 막는다
    private func combos(except target: Target) -> [KeyCombo: String] {
        var combos = Self.reserved
        if case .app = target {} else {
            for item in shortcuts.items { if let combo = item.combo { combos[combo] = MenuBarController.name(of: item.bundleID) } }
        }
        if case .window = target {} else {
            for item in windowShortcuts.items { if let combo = item.combo { combos[combo] = "창 관리 · \(item.action.title)" } }
        }
        if target != .search, let searchShortcut { combos[searchShortcut] = "앱 검색" }
        return combos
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
        var failed: Set<Target> = []
        func add(_ target: Target, _ combo: KeyCombo, _ action: @escaping () -> Void) {
            let hotKey = HotKey(keyCode: combo.keyCode, modifiers: combo.modifiers)
            hotKey.onPress = { MainActor.assumeIsolated { action() } }
            if !hotKey.isRegistered { failed.insert(target) }
            hotKeys[target] = hotKey
        }
        for item in shortcuts.items {
            guard let combo = item.combo else { continue }
            let id = item.bundleID
            add(.app(id), combo) { [weak self] in self?.launch(id) }
        }
        for item in windowShortcuts.items {
            guard let combo = item.combo else { continue }
            let action = item.action
            add(.window(action), combo) { [weak self] in self?.windows.perform(action) }
        }
        if let searchShortcut {
            add(.search, searchShortcut) { [weak self] in self?.onSearch?() }
        }
        self.failed = failed
    }

    private func save() {
        if let data = try? shortcuts.encoded() { UserDefaults.standard.set(data, forKey: Self.key) }
        if let data = try? windowShortcuts.encoded() { UserDefaults.standard.set(data, forKey: Self.windowKey) }
        if let data = try? JSONEncoder().encode([searchShortcut].compactMap { $0 }) { UserDefaults.standard.set(data, forKey: Self.searchKey) }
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

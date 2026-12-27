import AppKit
import QuiverCore

/// 키보드별 키 매핑과 마우스 휠 스크롤 뒤집기
@MainActor
final class InputController: ObservableObject {
    /// 연결된 키보드 (같은 모델은 하나로)
    struct Keyboard: Identifiable, Equatable {
        var id: KeyboardID
        var name: String
        var isBuiltIn: Bool
    }

    @Published private(set) var settings: KeyRemapSettings
    @Published private(set) var keyboards: [Keyboard] = []
    @Published var flipsWheel: Bool {
        didSet {
            UserDefaults.standard.set(flipsWheel, forKey: Self.flipKey)
            scrollFlipper.setEnabled(flipsWheel)
        }
    }
    @Published private(set) var isKarabinerRunning = false
    @Published private(set) var message: String?

    private static let settingsKey = "keyRemap"
    private static let writtenKey = "keyRemapWritten"
    private static let flipKey = "flipMouseWheel"

    private let scrollFlipper = ScrollFlipper()
    private var watcher: HIDServiceWatcher?
    private var pending: [DispatchWorkItem] = []

    init() {
        let defaults = UserDefaults.standard
        settings = defaults.data(forKey: Self.settingsKey).flatMap { try? JSONDecoder().decode(KeyRemapSettings.self, from: $0) }
            ?? .defaults
        flipsWheel = defaults.bool(forKey: Self.flipKey)
    }

    func start() {
        apply()
        scrollFlipper.setEnabled(flipsWheel)
        watcher = HIDServiceWatcher { [weak self] in
            MainActor.assumeIsolated { self?.devicesChanged() }
        }
    }

    /// 끌 때 Quiver 가 건 매핑만 지운다. 다른 앱이 건 매핑은 남는다
    func shutdown() {
        pending.forEach { $0.cancel() }
        watcher = nil
        scrollFlipper.setEnabled(false)
        write(KeyRemapSettings())
    }

    func refresh() {
        loadKeyboards()
        isKarabinerRunning = Self.karabinerRunning()
    }

    // MARK: 설정 바꾸기

    /// keyboard 가 nil 이면 모든 키보드. to 가 nil 이면 그 매핑을 지운다
    func set(_ to: RemapKey?, from: RemapKey, keyboard: KeyboardID?) {
        let name = keyboard.flatMap { id in keyboards.first { $0.id == id }?.name } ?? ""
        settings.set(to, from: from, keyboard: keyboard, name: name)
        save()
    }

    /// 아직 매핑하지 않은 키 하나를 Esc 로 바꾸는 줄을 더한다. 고르는 건 화면에서 한다
    func addMapping(keyboard: KeyboardID?) {
        let used = Set((keyboard.flatMap { settings.profile(for: $0)?.mappings } ?? (keyboard == nil ? settings.common : [])).map(\.from))
        guard let from = RemapKey.allCases.first(where: { !used.contains($0) }) else { return }
        set(from == .escape ? .capsLock : .escape, from: from, keyboard: keyboard)
    }

    func removeKeyboard(_ keyboard: KeyboardID) {
        settings.removeKeyboard(keyboard)
        save()
    }

    func name(of keyboard: KeyboardID) -> String {
        keyboards.first { $0.id == keyboard }?.name ?? settings.profile(for: keyboard)?.name ?? "키보드"
    }

    func isConnected(_ keyboard: KeyboardID) -> Bool {
        keyboards.contains { $0.id == keyboard }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: Self.settingsKey) }
        message = nil
        apply()
    }

    // MARK: 적용

    private func devicesChanged() {
        // 새 키보드의 서비스가 다 뜨기를 잠시 기다리고, 입력기 등 다른 앱이 매핑을 덮어쓸 수 있어 한 번 더 건다
        pending.forEach { $0.cancel() }
        pending = [0.5, 3].map { delay in
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.apply() } }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            return work
        }
    }

    private func apply() {
        write(settings)
        loadKeyboards()
    }

    /// 연결된 모든 키보드에 매핑을 건다. 바뀌는 게 없는 키보드는 건드리지 않는다
    private func write(_ settings: KeyRemapSettings) {
        let defaults = UserDefaults.standard
        let written = Set((defaults.array(forKey: Self.writtenKey) as? [NSNumber] ?? []).map(\.uint64Value))
        let managed = written.union(settings.sources.map(\.usage))
        var failed = false
        for service in KeyboardDevices.services() {
            let merged = UserKeyMapping.merged(existing: service.mapping, ours: settings.mappings(for: service.keyboard), managed: managed)
            guard merged != service.mapping else { continue }
            if !KeyboardDevices.set(merged, on: service) { failed = true }
        }
        if failed {
            message = "일부 키보드에 매핑을 걸지 못했어요"
        } else {
            defaults.set(settings.sources.map { NSNumber(value: $0.usage) }, forKey: Self.writtenKey)
        }
    }

    private func loadKeyboards() {
        var seen = Set<KeyboardID>()
        let loaded = KeyboardDevices.services()
            .filter { seen.insert($0.keyboard).inserted }
            .map { Keyboard(id: $0.keyboard, name: $0.name, isBuiltIn: $0.isBuiltIn) }
            .sorted { ($0.isBuiltIn ? 0 : 1, $0.name) < ($1.isBuiltIn ? 0 : 1, $1.name) }
        if loaded != keyboards { keyboards = loaded }
        // 저장된 이름을 지금 키보드가 알려 주는 이름으로 맞춘다
        var named = settings
        for keyboard in loaded {
            if let index = named.keyboards.firstIndex(where: { $0.keyboard == keyboard.id }) { named.keyboards[index].name = keyboard.name }
        }
        if named != settings {
            settings = named
            if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: Self.settingsKey) }
        }
    }

    private static func karabinerRunning() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        process.arguments = ["-q", "-f", "Karabiner-Core-Service|karabiner_grabber"]
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}

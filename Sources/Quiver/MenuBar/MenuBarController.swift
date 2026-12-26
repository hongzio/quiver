import AppKit
import QuiverCore

/// 앱마다 메뉴 막대에 늘 보임 / 숨김 / 끔 을 정한다. 시스템 설정 > 메뉴 막대의 앱별 허용을 바꿔서 한다.
/// 숨긴 앱은 전용 아이콘을 눌러 펼친 동안에만 허용한다
@MainActor
final class MenuBarController: NSObject, ObservableObject {
    @Published var autoCollapse: Bool {
        didSet { UserDefaults.standard.set(autoCollapse, forKey: Self.autoCollapseKey) }
    }
    @Published private(set) var apps: [MenuBarApp] = []
    @Published private(set) var layout: MenuBarLayout

    private static let hiddenKey = "menuBarHiddenApps"
    private static let autoCollapseKey = "menuBarAutoCollapse"
    private static let autoCollapseDelay: TimeInterval = 10
    private var revealItem: NSStatusItem?
    private var timer: Timer?

    override init() {
        UserDefaults.standard.register(defaults: [Self.autoCollapseKey: true])
        autoCollapse = UserDefaults.standard.bool(forKey: Self.autoCollapseKey)
        layout = MenuBarLayout(hidden: Set(UserDefaults.standard.stringArray(forKey: Self.hiddenKey) ?? []))
        super.init()
    }

    func start() {
        // 펼친 채로 꺼졌을 수 있으니 숨긴 앱부터 다시 끈다
        reveal(false)
        loadApps()
    }

    func shutdown() {
        reveal(false)
    }

    func mode(of app: MenuBarApp) -> MenuBarMode {
        layout.mode(of: app)
    }

    func setMode(_ mode: MenuBarMode, for app: MenuBarApp) {
        let allowed = layout.set(mode, for: app.bundleID)
        save()
        write([app.bundleID: allowed])
        loadApps()
    }

    func toggleReveal() {
        reveal(!layout.isRevealed)
    }

    private func reveal(_ revealed: Bool) {
        timer?.invalidate()
        write(layout.reveal(revealed))
        if revealed, autoCollapse {
            timer = Timer.scheduledTimer(withTimeInterval: Self.autoCollapseDelay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.reveal(false) }
            }
        }
        updateRevealItem()
    }

    func loadApps() {
        do {
            let own = Bundle.main.bundleIdentifier
            let loaded = try MenuBarApps.parse(ControlCenterStore.read())
            layout.adopt(loaded)
            save()
            // Quiver 를 끄면 설정을 열 방법이 없어지므로 목록에서 뺀다
            apps = loaded
                .filter { $0.bundleID != own }
                .sorted { Self.name(of: $0.bundleID).localizedCaseInsensitiveCompare(Self.name(of: $1.bundleID)) == .orderedAscending }
        } catch {
            NSLog("Quiver: 메뉴 막대 설정 읽기 실패: \(error)")
        }
        updateRevealItem()
    }

    private func write(_ changes: [String: Bool]) {
        guard !changes.isEmpty else { return }
        do {
            try ControlCenterStore.write(MenuBarApps.setting(changes, in: ControlCenterStore.read()))
        } catch {
            NSLog("Quiver: 메뉴 막대 설정 쓰기 실패: \(error)")
        }
    }

    private func save() {
        UserDefaults.standard.set(layout.hidden.sorted(), forKey: Self.hiddenKey)
    }

    /// 숨긴 앱이 있을 때만 보이는 전용 아이콘. 누르면 펼치고 다시 누르면 접는다
    private func updateRevealItem() {
        guard !layout.hidden.isEmpty else {
            if let revealItem { NSStatusBar.system.removeStatusItem(revealItem) }
            revealItem = nil
            return
        }
        let item = revealItem ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if revealItem == nil {
            item.autosaveName = "quiver_reveal"
            item.button?.target = self
            item.button?.action = #selector(revealClicked)
            revealItem = item
        }
        let name = layout.isRevealed ? "chevron.compact.right" : "chevron.compact.left"
        item.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: layout.isRevealed ? "숨기기" : "숨긴 아이콘 보기")
        item.button?.toolTip = layout.isRevealed ? "숨긴 메뉴바 아이콘 다시 숨기기" : "숨긴 메뉴바 아이콘 보기"
    }

    @objc private func revealClicked() {
        toggleReveal()
    }

    /// 정렬과 화면 그리기마다 Launch Services 에 묻지 않도록 이름은 기억해 둔다 (몇십 개라 작다)
    private static var names: [String: String] = [:]

    static func name(of bundleID: String) -> String {
        if let name = names[bundleID] { return name }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        names[bundleID] = name
        return name
    }

    /// 아이콘은 기억하지 않고, 작은 크기만 그리게 해서 큰 해상도를 풀지 않는다
    static func icon(of bundleID: String) -> NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map {
            let icon = NSWorkspace.shared.icon(forFile: $0.path)
            icon.size = NSSize(width: 18, height: 18)
            return icon
        }
    }
}

/// 시스템 설정 > 메뉴 막대의 앱별 허용이 저장되는 Control Center 설정.
/// cfprefsd 를 거쳐 써야 Control Center 가 바로 반영하므로 defaults 명령을 쓴다.
/// 다른 앱 데이터 보호 때문에 전체 디스크 접근 권한이 있어야 한다 (macOS 가 따로 묻지 않는다)
enum ControlCenterStore {
    private static var domain: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return home + "/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter"
    }
    private static let key = "trackedApplications"

    static func read() throws -> Data {
        let output = try run(["export", domain, "-"])
        let plist = try PropertyListSerialization.propertyList(from: output, format: nil) as? [String: Any]
        guard let data = plist?[key] as? Data else { throw MenuBarApps.Failure.unreadable }
        return data
    }

    static func write(_ data: Data) throws {
        let hex = data.map { String(format: "%02x", $0) }.joined()
        _ = try run(["write", domain, key, "-data", hex])
    }

    private static func run(_ arguments: [String]) throws -> Data {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw MenuBarApps.Failure.unreadable }
        return data
    }
}

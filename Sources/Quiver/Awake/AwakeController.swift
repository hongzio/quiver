import Foundation
import IOKit.pwr_mgt
import QuiverCore
import ServiceManagement

@MainActor
final class AwakeController: ObservableObject {
    @Published var settings: AwakeSettings {
        didSet {
            save()
            refresh()
        }
    }
    @Published private(set) var plan = AwakePlan()
    @Published private(set) var state = PowerState(isOnAC: true, batteryPercent: nil)
    @Published private(set) var needsPermission = false

    var isActive: Bool { plan.preventSleep }
    var isRuleInstalled: Bool { SudoersRule.isInstalled }
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    private static let settingsKey = "awakeSettings"
    private static let askedPermissionKey = "askedPermission"
    private let monitor = PowerMonitor()
    private let systemAssertion = SleepAssertion(type: kIOPMAssertionTypePreventUserIdleSystemSleep)
    private let displayAssertion = SleepAssertion(type: kIOPMAssertionTypePreventUserIdleDisplaySleep)
    private let lidSleep = LidSleepController()
    private let lidDisplay = LidDisplayController()
    private var timer: Timer?

    init() {
        let data = UserDefaults.standard.data(forKey: Self.settingsKey)
        settings = data.flatMap { try? JSONDecoder().decode(AwakeSettings.self, from: $0) } ?? AwakeSettings()
    }

    func start() {
        monitor.onChange = { [weak self] in
            MainActor.assumeIsolated { self?.refresh() }
        }
        monitor.start()
        // 알림을 놓쳤거나 외부에서 설정이 바뀐 경우를 대비
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
        requestPermissionsOnFirstLaunch()
    }

    func refresh() {
        state = monitor.current
        plan = AwakePlan.make(settings: settings, state: state)
        systemAssertion.set(plan.preventSleep)
        displayAssertion.set(plan.keepDisplayOn)
        needsPermission = !lidSleep.apply(wanted: plan.preventLidSleep)
        lidDisplay.set(watching: plan.preventLidSleep && !needsPermission && !plan.keepDisplayOn)
    }

    /// 필요한 권한은 처음 실행할 때 한 번에 묻는다. 거절하면 메뉴의 "권한 설치"로 다시 할 수 있다
    private func requestPermissionsOnFirstLaunch() {
        guard !UserDefaults.standard.bool(forKey: Self.askedPermissionKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.askedPermissionKey)
        guard !isRuleInstalled else { return }
        // 메뉴바 아이콘이 먼저 뜨도록 실행이 끝난 뒤에 암호 창을 연다
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.installRule() }
        }
    }

    func installRule() {
        _ = SudoersRule.install()
        refresh()
    }

    func removeRule() {
        // 규칙이 있는 동안 먼저 잠자기 설정을 되돌린다
        settings.onAC.preventLidSleep = false
        settings.onBattery.preventLidSleep = false
        guard !needsPermission else { return }
        _ = SudoersRule.remove()
        refresh()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Quiver: 로그인 항목 변경 실패: \(error)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func shutdown() {
        timer?.invalidate()
        systemAssertion.set(false)
        displayAssertion.set(false)
        lidDisplay.set(watching: false)
        lidSleep.apply(wanted: false)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.settingsKey)
        }
    }
}

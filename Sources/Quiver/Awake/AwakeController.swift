import AppKit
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
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    private static let settingsKey = "awakeSettings"
    private let monitor = PowerMonitor()
    private let systemAssertion = SleepAssertion(type: kIOPMAssertionTypePreventUserIdleSystemSleep)
    private let displayAssertion = SleepAssertion(type: kIOPMAssertionTypePreventUserIdleDisplaySleep)
    private let lidSleep = LidSleepController()
    private let lidDisplay = LidDisplayController()
    private var wakeObserver: NSObjectProtocol?
    private var lockObservers: [NSObjectProtocol] = []
    /// 화면이 잠겨 있으면 화면 켜두기를 잠시 풀어 화면이 꺼지게 한다. 시스템 잠자기 방지는 그대로다
    private var isScreenLocked = false
    /// 마지막으로 pmset 에 맞춘 덮개 설정. 같으면 pmset 을 다시 부르지 않는다
    private var appliedLidSleep: Bool?

    init() {
        let data = UserDefaults.standard.data(forKey: Self.settingsKey)
        settings = data.flatMap { try? JSONDecoder().decode(AwakeSettings.self, from: $0) } ?? AwakeSettings()
    }

    func start() {
        monitor.onChange = { [weak self] in
            MainActor.assumeIsolated { self?.refresh() }
        }
        monitor.start()
        // 주기적으로 확인하지 않고, 잠자기에서 깨어날 때와 창을 열 때 외부에서 바뀐 설정을 다시 읽는다
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(force: true) }
        }
        // 화면 잠금 알림은 공개 상수가 없어 이름으로 받는다
        let distributed = DistributedNotificationCenter.default()
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            lockObservers.append(distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenLocked(locked) }
            })
        }
        refresh(force: true)
    }

    private func screenLocked(_ locked: Bool) {
        guard locked != isScreenLocked else { return }
        isScreenLocked = locked
        refresh()
        // 화면 켜 두기 중에 잠갔으면 기다리지 않고 바로 끈다
        if locked && plan.keepDisplayOn { LidDisplayController.sleepDisplay() }
    }

    /// 전원 알림(배터리 1% 마다 온다)에는 바뀐 것만 반영한다. force 면 pmset 상태도 다시 읽는다
    func refresh(force: Bool = false) {
        let state = monitor.current
        if state != self.state { self.state = state }
        let plan = AwakePlan.make(settings: settings, state: state)
        if plan != self.plan { self.plan = plan }
        systemAssertion.set(plan.preventSleep)
        displayAssertion.set(plan.keepDisplayOn && !isScreenLocked)
        if force || needsPermission || appliedLidSleep != plan.preventLidSleep {
            let ok = lidSleep.apply(wanted: plan.preventLidSleep)
            appliedLidSleep = ok ? plan.preventLidSleep : nil
            if needsPermission == ok { needsPermission = !ok }
        }
        lidDisplay.set(watching: plan.preventLidSleep && !needsPermission && !plan.keepDisplayOn)
    }

    func installRule() {
        _ = SudoersRule.install()
        refresh(force: true)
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
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        lockObservers.forEach(DistributedNotificationCenter.default().removeObserver)
        lockObservers = []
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

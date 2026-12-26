import AppKit
import ApplicationServices

/// Quiver 기능에 필요한 macOS 권한을 한곳에서 확인하고 요청한다
@MainActor
final class PermissionsController: ObservableObject {
    enum Kind: CaseIterable, Identifiable {
        case admin, accessibility, fullDiskAccess
        var id: Self { self }
    }

    @Published private(set) var granted: Set<Kind> = []

    var missingCount: Int { Kind.allCases.count - granted.count }

    private let awake: AwakeController
    private var timer: Timer?
    private static let askedAdminKey = "askedPermission"
    private static let askedAccessibilityKey = "askedAccessibility"

    init(awake: AwakeController) {
        self.awake = awake
        refresh()
    }

    func refresh() {
        var now: Set<Kind> = []
        if SudoersRule.isInstalled { now.insert(.admin) }
        if AXIsProcessTrusted() { now.insert(.accessibility) }
        // 전체 디스크 접근은 묻는 API 가 없어 실제로 읽어 본다
        if (try? ControlCenterStore.read()) != nil { now.insert(.fullDiskAccess) }
        if now != granted { granted = now }
    }

    /// 권한 탭이 보이는 동안 시스템 설정에서 바꾼 것을 바로 반영한다
    func watch(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        guard on else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer?.tolerance = 0.5
    }

    func request(_ kind: Kind) {
        switch kind {
        case .admin:
            awake.installRule()
        case .accessibility:
            // 목록에 Quiver 를 올려 두고 설정을 연다
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            openSettings("Privacy_Accessibility")
        case .fullDiskAccess:
            openSettings("Privacy_AllFiles")
        }
        refresh()
    }

    func removeAdmin() {
        awake.removeRule()
        refresh()
    }

    /// 처음 실행할 때 한 번 관리자 암호와 손쉬운 사용 권한을 이어서 묻는다.
    /// 그래도 빠진 권한이 있으면 다음에 창을 열 때 권한 탭부터 보인다
    func requestOnFirstLaunch() {
        let defaults = UserDefaults.standard
        var asked = false
        if !defaults.bool(forKey: Self.askedAdminKey) {
            defaults.set(true, forKey: Self.askedAdminKey)
            asked = true
            if !granted.contains(.admin) { awake.installRule() }
        }
        if !defaults.bool(forKey: Self.askedAccessibilityKey) {
            defaults.set(true, forKey: Self.askedAccessibilityKey)
            asked = true
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        refresh()
        if asked && missingCount > 0 { defaults.set("permissions", forKey: "menuTab") }
    }

    private func openSettings(_ anchor: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!)
    }
}

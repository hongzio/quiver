import AppKit
import IOKit
import QuiverCore

/// `disablesleep`이 걸려 있으면 macOS는 덮개를 닫아도 화면을 끄거나 잠그지 않는다.
/// 덮개가 닫혔다는 알림을 받아 대신 잠그고 끈다.
final class LidDisplayController {
    // IOPM.h 의 kIOPMMessageClamshellStateChange, kClamshellStateBit. 매크로라 Swift 로 넘어오지 않는다
    private static let clamshellMessage: UInt32 = 0xE003_4100
    private static let closedBit = 1

    private var display = LidDisplay()
    private var port: IONotificationPortRef?
    private var notifier: io_object_t = 0
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    func set(watching: Bool) {
        guard watching != (port != nil) else { return }
        if watching { start() } else { stop() }
    }

    private func start() {
        let root = rootDomain
        guard root != 0 else { return }
        defer { IOObjectRelease(root) }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port).takeUnretainedValue(), .commonModes)

        let result = IOServiceAddInterestNotification(port, root, kIOGeneralInterest, { context, _, message, argument in
            guard let context, message == LidDisplayController.clamshellMessage else { return }
            let controller = Unmanaged<LidDisplayController>.fromOpaque(context).takeUnretainedValue()
            controller.update(lidClosed: Int(bitPattern: argument) & LidDisplayController.closedBit != 0)
        }, Unmanaged.passUnretained(self).toOpaque(), &notifier)
        if result != KERN_SUCCESS { NSLog("Quiver: 덮개 알림 등록 실패: \(result)") }

        // 덮개가 닫힌 채 화면이 다시 켜지거나 외부 화면이 빠지는 경우
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.screensDidWakeNotification)
        observe(.default, NSApplication.didChangeScreenParametersNotification)
        update(lidClosed: isLidClosed)
    }

    private func stop() {
        observers.forEach { center, observer in center.removeObserver(observer) }
        observers = []
        if notifier != 0 { IOObjectRelease(notifier) }
        notifier = 0
        if let port { IONotificationPortDestroy(port) }
        port = nil
        display = LidDisplay()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.update(lidClosed: self.isLidClosed)
        }
        observers.append((center, observer))
    }

    private func update(lidClosed: Bool) {
        switch display.update(lidClosed: lidClosed, hasExternalDisplay: hasExternalDisplay) {
        case .none: break
        case .sleep: Self.sleepDisplay()
        case .lockAndSleep:
            lockScreen()
            Self.sleepDisplay()
        }
    }

    static func sleepDisplay() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["displaysleepnow"]
        do {
            try process.run()
        } catch {
            NSLog("Quiver: 화면 끄기 실패: \(error)")
        }
    }

    /// 메뉴 막대의 "화면 잠금"과 같은 잠금. 공개 API가 없어 login.framework 를 직접 부른다
    private func lockScreen() {
        let path = "/System/Library/PrivateFrameworks/login.framework/Versions/Current/login"
        guard let library = dlopen(path, RTLD_LAZY),
              let symbol = dlsym(library, "SACLockScreenImmediate") else {
            NSLog("Quiver: 화면을 잠글 수 없습니다")
            return
        }
        typealias Lock = @convention(c) () -> Int32
        _ = unsafeBitCast(symbol, to: Lock.self)()
    }

    private var rootDomain: io_service_t {
        IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    }

    private var isLidClosed: Bool {
        let root = rootDomain
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
        return value?.takeRetainedValue() as? Bool ?? false
    }

    private var hasExternalDisplay: Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return false }
        return ids.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }
}

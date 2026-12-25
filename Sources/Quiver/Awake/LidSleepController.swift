import Foundation
import QuiverCore

/// 덮개를 닫아도 잠들지 않도록 `pmset disablesleep`을 관리한다.
/// 이 설정은 앱이 죽어도 남기 때문에 감시 프로세스와 소유 표시로 복구한다.
final class LidSleepController {
    private let ownedKey = "lidSleepOwned"
    private var watchdog: Process?

    private var isOwned: Bool {
        get { UserDefaults.standard.bool(forKey: ownedKey) }
        set { UserDefaults.standard.set(newValue, forKey: ownedKey) }
    }

    var isSleepDisabled: Bool {
        LidSleepAction.parseSleepDisabled(run("/usr/bin/pmset", ["-g"]).output)
    }

    /// 원하는 상태로 맞춘다. 권한이 없어 실패하면 false
    @discardableResult
    func apply(wanted: Bool) -> Bool {
        switch LidSleepAction.decide(wanted: wanted, isDisabled: isSleepDisabled, isOwned: isOwned) {
        case .disableSleep:
            guard setDisableSleep(true) else { return false }
            isOwned = true
            startWatchdog()
        case .restoreSleep:
            stopWatchdog()
            guard setDisableSleep(false) else { startWatchdog(); return false }
            isOwned = false
        case .releaseOwnership:
            stopWatchdog()
            isOwned = false
        case .none:
            if wanted && isOwned && watchdog?.isRunning != true { startWatchdog() }
        }
        return true
    }

    private func setDisableSleep(_ on: Bool) -> Bool {
        run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", on ? "1" : "0"]).status == 0
    }

    /// 앱이 비정상 종료되면 잠자기 설정을 되돌리는 셸 프로세스
    private func startWatchdog() {
        stopWatchdog()
        let script = """
        while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 5; done
        /usr/bin/sudo -n /usr/bin/pmset -a disablesleep 0
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "quiver-watchdog", String(ProcessInfo.processInfo.processIdentifier)]
        do {
            try process.run()
            watchdog = process
        } catch {
            NSLog("Quiver: watchdog 실행 실패: \(error)")
        }
    }

    private func stopWatchdog() {
        watchdog?.terminate()
        watchdog?.waitUntilExit()
        watchdog = nil
    }

    private func run(_ path: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return (-1, "")
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

import Foundation
import QuiverCore

/// 덮개를 닫아도 잠들지 않도록 `pmset disablesleep`을 관리한다.
/// 이 설정은 앱이 죽어도 남기 때문에 감시 프로세스와 소유 표시로 복구한다.
final class LidSleepController {
    private let ownedKey = "lidSleepOwned"
    private var watchdog: Process?
    /// 감시 프로세스의 표준 입력. Quiver 가 어떻게 죽든 커널이 쓰는 쪽을 닫아 감시 프로세스가 깨어난다
    private var lifeline: Pipe?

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

    /// 앱이 비정상 종료되면 잠자기 설정을 되돌리는 셸 프로세스.
    /// 주기적으로 확인하지 않고 표준 입력이 끝날 때까지(Quiver 가 죽을 때까지) 잠들어 있다
    private func startWatchdog() {
        stopWatchdog()
        let script = """
        while read -r _; do :; done
        /usr/bin/sudo -n /usr/bin/pmset -a disablesleep 0
        """
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "quiver-watchdog"]
        process.standardInput = pipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            // 읽는 쪽은 감시 프로세스만 가진다
            try? pipe.fileHandleForReading.close()
            watchdog = process
            lifeline = pipe
        } catch {
            NSLog("Quiver: watchdog 실행 실패: \(error)")
        }
    }

    private func stopWatchdog() {
        watchdog?.terminate()
        watchdog?.waitUntilExit()
        watchdog = nil
        try? lifeline?.fileHandleForWriting.close()
        lifeline = nil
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

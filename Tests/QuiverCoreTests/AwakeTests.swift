import XCTest
@testable import QuiverCore

final class AwakeTests: XCTestCase {
    private func settings() -> AwakeSettings {
        var s = AwakeSettings()
        s.onAC = PowerProfile(preventSleep: true, preventLidSleep: true)
        s.onBattery = PowerProfile(preventSleep: true)
        return s
    }

    private func plan(_ s: AwakeSettings, ac: Bool, battery: Int? = 80, hot: Bool = false) -> AwakePlan {
        AwakePlan.make(settings: s, state: PowerState(isOnAC: ac, batteryPercent: battery, isOverheating: hot))
    }

    func testProfileFollowsPowerSource() {
        XCTAssertEqual(plan(settings(), ac: true), AwakePlan(preventSleep: true, preventLidSleep: true))
        XCTAssertEqual(plan(settings(), ac: false), AwakePlan(preventSleep: true))
    }

    func testMasterSwitchOff() {
        var s = settings()
        s.isEnabled = false
        XCTAssertEqual(plan(s, ac: true), AwakePlan())
    }

    func testLidAndDisplayNeedPreventSleep() {
        var s = settings()
        s.onAC = PowerProfile(preventSleep: false, preventLidSleep: true, keepDisplayOn: true)
        XCTAssertEqual(plan(s, ac: true), AwakePlan())
    }

    func testLowBatteryReleasesEverythingOnlyOnBattery() {
        XCTAssertEqual(plan(settings(), ac: false, battery: 20), AwakePlan(limit: .lowBattery))
        XCTAssertTrue(plan(settings(), ac: false, battery: 21).preventSleep)
        XCTAssertTrue(plan(settings(), ac: true, battery: 5).preventSleep)
    }

    func testOverheatingReleasesLidOnly() {
        XCTAssertEqual(plan(settings(), ac: true, hot: true),
                       AwakePlan(preventSleep: true, limit: .overheating))
    }

    func testLidSleepOwnership() {
        XCTAssertEqual(LidSleepAction.decide(wanted: true, isDisabled: false, isOwned: false), .disableSleep)
        XCTAssertEqual(LidSleepAction.decide(wanted: true, isDisabled: true, isOwned: false), .none)
        XCTAssertEqual(LidSleepAction.decide(wanted: false, isDisabled: true, isOwned: true), .restoreSleep)
        // 사용자가 직접 켠 설정은 건드리지 않는다
        XCTAssertEqual(LidSleepAction.decide(wanted: false, isDisabled: true, isOwned: false), .none)
        XCTAssertEqual(LidSleepAction.decide(wanted: false, isDisabled: false, isOwned: true), .releaseOwnership)
    }

    func testParsePmset() {
        XCTAssertTrue(LidSleepAction.parseSleepDisabled("System-wide power settings:\n SleepDisabled\t\t1\n"))
        XCTAssertFalse(LidSleepAction.parseSleepDisabled(" SleepDisabled\t\t0\n sleep 1\n"))
        XCTAssertFalse(LidSleepAction.parseSleepDisabled(" sleep 1\n"))
    }

    func testClosingTheLidLocksOnce() {
        var display = LidDisplay()
        XCTAssertEqual(display.update(lidClosed: false, hasExternalDisplay: false), .none)
        XCTAssertEqual(display.update(lidClosed: true, hasExternalDisplay: false), .lockAndSleep)
        XCTAssertEqual(display.update(lidClosed: true, hasExternalDisplay: false), .sleep)
        XCTAssertEqual(display.update(lidClosed: false, hasExternalDisplay: false), .none)
        XCTAssertEqual(display.update(lidClosed: true, hasExternalDisplay: false), .lockAndSleep)
    }

    func testExternalDisplayIsLeftAloneUntilUnplugged() {
        var display = LidDisplay()
        XCTAssertEqual(display.update(lidClosed: true, hasExternalDisplay: true), .none)
        XCTAssertEqual(display.update(lidClosed: true, hasExternalDisplay: false), .lockAndSleep)
    }
}
